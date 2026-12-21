// =====================================================================================================================
// (c) Copyright 2026. All rights reserved.
// Module       : CBB_SIMD_FP_SUM_RED
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/28
// Description  : Reduces a SIMD floating-point vector to one floating-point result. The levelized tree uses 24 guard
//                bits, register-bypasses an unpaired node, and rounds to the target format only at the final pack stage.
//                Supported compliance modes are 0, 1, and 3. Pipeline latency is $clog2(LANE_NUM)+2 cycles.
// =====================================================================================================================

`ifndef CBB_SIMD_FP_SUM_RED_V
`define CBB_SIMD_FP_SUM_RED_V

module CBB_SIMD_FP_SUM_RED
  #(
   parameter LANE_NUM                            = 8,                          // SIMD lane count: any integer from 2 to 64
   parameter SIG_WIDTH                           = 23,                         // Fraction field width: 1 to 52
   parameter EXP_WIDTH                           = 8,                          // Exponent field width: 2 to 11
   parameter IEEE_COMPLIANCE                     = 3                           // 0=FTZ, 1=legacy NaN, 3=IEEE-like
   )
   (
   input                                         clk,                          // System clock
   input                                         rst_n,                        // Asynchronous reset, active low
   input           [LANE_NUM*(SIG_WIDTH+EXP_WIDTH+1)-1:0]
                                                 data_i,                       // Packed SIMD input vector
   input           [2:0]                         rnd,                          // Rounding mode: RNE/RTZ/RUP/RDN
   output wire     [SIG_WIDTH+EXP_WIDTH:0]       z,                            // Reduced floating-point result
   output wire     [7:0]                         status                        // Result and exception status
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam GUARD_BITS                            = 24;
localparam FP_WIDTH                              = SIG_WIDTH + EXP_WIDTH + 1;
localparam INT_SIG_WIDTH                         = SIG_WIDTH + GUARD_BITS + 1;
localparam EXP_BIAS_VALUE                        = (1 << (EXP_WIDTH - 1)) - 1;
localparam EXP_RANGE_EXTRA                       = (SIG_WIDTH > 6) ? SIG_WIDTH : 6;
localparam INT_EXP_WIDTH                         = $clog2(EXP_BIAS_VALUE + EXP_RANGE_EXTRA + 1) + 1;
localparam EXT_WORK_WIDTH                        = INT_SIG_WIDTH + 3;
localparam PACK_WIDTH                            = INT_SIG_WIDTH + 3;
localparam TARGET_SIG_WIDTH                      = SIG_WIDTH + 1;
localparam NODE_WIDTH                            = 1 + INT_EXP_WIDTH + INT_SIG_WIDTH + 5;
localparam RESULT_WIDTH                          = FP_WIDTH + 8;
localparam NODE_INEXACT_IDX                      = 0;
localparam NODE_INVALID_IDX                      = 1;
localparam NODE_NAN_IDX                          = 2;
localparam NODE_INF_IDX                          = 3;
localparam NODE_ZERO_IDX                         = 4;
localparam NODE_SIG_LSB                          = 5;
localparam NODE_SIG_MSB                          = NODE_SIG_LSB + INT_SIG_WIDTH - 1;
localparam NODE_EXP_LSB                          = NODE_SIG_MSB + 1;
localparam NODE_EXP_MSB                          = NODE_EXP_LSB + INT_EXP_WIDTH - 1;
localparam NODE_SIGN_IDX                         = NODE_WIDTH - 1;
localparam TREE_LEVELS                           = $clog2(LANE_NUM);
localparam TREE_ARRAY_NUM                        = (TREE_LEVELS + 1) * LANE_NUM;
localparam TREE_ROOT_IDX                         = TREE_LEVELS * LANE_NUM;
localparam RND_NEAREST_EVEN                      = 3'b000;
localparam RND_ZERO                              = 3'b001;
localparam RND_POS_INF                           = 3'b010;
localparam RND_NEG_INF                           = 3'b011;
localparam signed [INT_EXP_WIDTH-1:0] EXP_ONE    = {{(INT_EXP_WIDTH-1){1'b0}}, 1'b1};
localparam signed [INT_EXP_WIDTH-1:0] EXP_BIAS   = {{(INT_EXP_WIDTH-EXP_WIDTH){1'b0}},
                                                   1'b0, {(EXP_WIDTH-1){1'b1}}};
localparam signed [INT_EXP_WIDTH-1:0] EXP_MIN    = EXP_ONE - EXP_BIAS;
localparam signed [INT_EXP_WIDTH-1:0] EXP_MAX    = EXP_BIAS;

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signal Declarations
// ---------------------------------------------------------------------------------------------------------------------
wire               [RESULT_WIDTH-1:0]            result_comb;
wire               [FP_WIDTH-1:0]                z_comb;
wire               [7:0]                         status_comb;
reg                [NODE_WIDTH-1:0]              tree_data [0:TREE_ARRAY_NUM-1];
reg                [2:0]                         rnd_pipe [0:TREE_LEVELS];
reg                                              live_pipe [0:TREE_LEVELS];
reg                [FP_WIDTH-1:0]                z_reg;
reg                [7:0]                         status_reg;
genvar                                           leaf_idx;
genvar                                           tree_level_idx;
genvar                                           tree_node_idx;
genvar                                           ctrl_idx;

// ---------------------------------------------------------------------------------------------------------------------
// Extended-Width Shift-Right-Jam Function
// ---------------------------------------------------------------------------------------------------------------------
function [EXT_WORK_WIDTH-1:0] shift_ext_right_jam;
  input            [EXT_WORK_WIDTH-1:0]          value_i;
  input integer                                  shift_amount;
  reg              [EXT_WORK_WIDTH-1:0]          shifted_value;
  reg                                            sticky_value;
  integer                                        bit_idx;
  begin
    shifted_value       = {EXT_WORK_WIDTH{1'b0}};
    sticky_value        = 1'b0;
    if (shift_amount <= 32'sd0)
    begin
      shifted_value     = value_i;
    end
    else if (shift_amount >= EXT_WORK_WIDTH)
    begin
      shifted_value[0]  = |value_i[EXT_WORK_WIDTH-1:0];
    end
    else
    begin
      shifted_value     = value_i >> shift_amount;
      for (bit_idx = 0; bit_idx < EXT_WORK_WIDTH; bit_idx = bit_idx + 1)
      begin : EXT_STICKY_LOOP
        if (bit_idx < shift_amount)
        begin
          sticky_value  = sticky_value | value_i[bit_idx];
        end
      end
      shifted_value[0]  = shifted_value[0] | sticky_value;
    end
    shift_ext_right_jam = shifted_value;
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Final-Pack Shift-Right-Jam Function
// ---------------------------------------------------------------------------------------------------------------------
function [PACK_WIDTH-1:0] shift_pack_right_jam;
  input            [PACK_WIDTH-1:0]              value_i;
  input integer                                  shift_amount;
  reg              [PACK_WIDTH-1:0]              shifted_value;
  reg                                            sticky_value;
  integer                                        bit_idx;
  begin
    shifted_value       = {PACK_WIDTH{1'b0}};
    sticky_value        = 1'b0;
    if (shift_amount <= 32'sd0)
    begin
      shifted_value     = value_i;
    end
    else if (shift_amount >= PACK_WIDTH)
    begin
      shifted_value[0]  = |value_i[PACK_WIDTH-1:0];
    end
    else
    begin
      shifted_value     = value_i >> shift_amount;
      for (bit_idx = 0; bit_idx < PACK_WIDTH; bit_idx = bit_idx + 1)
      begin : PACK_STICKY_LOOP
        if (bit_idx < shift_amount)
        begin
          sticky_value  = sticky_value | value_i[bit_idx];
        end
      end
      shifted_value[0]  = shifted_value[0] | sticky_value;
    end
    shift_pack_right_jam     = shifted_value;
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Target-Format Decode Function
// ---------------------------------------------------------------------------------------------------------------------
function [NODE_WIDTH-1:0] decode_fp;
  input            [FP_WIDTH-1:0]                data_value;
  reg                                            sign_value;
  reg signed       [INT_EXP_WIDTH-1:0]           exp_value;
  reg              [INT_SIG_WIDTH-1:0]           sig_value;
  reg                                            zero_value;
  reg                                            inf_value;
  reg                                            nan_value;
  reg                                            invalid_value;
  reg                                            inexact_value;
  reg              [EXP_WIDTH-1:0]               exp_field;
  reg              [SIG_WIDTH-1:0]               sig_field;
  reg                                            exp_all_one;
  reg                                            exp_all_zero;
  reg                                            sig_all_zero;
  reg                                            decode_found;
  integer                                        decode_idx;
  integer                                        decode_shift;
  begin
    sign_value          = data_value[FP_WIDTH-1];
    exp_value           = {INT_EXP_WIDTH{1'b0}};
    sig_value           = {INT_SIG_WIDTH{1'b0}};
    zero_value          = 1'b0;
    inf_value           = 1'b0;
    nan_value           = 1'b0;
    invalid_value       = 1'b0;
    inexact_value       = 1'b0;
    exp_field           = data_value[FP_WIDTH-2:SIG_WIDTH];
    sig_field           = data_value[SIG_WIDTH-1:0];
    exp_all_one         = &exp_field[EXP_WIDTH-1:0];
    exp_all_zero        = ~|exp_field[EXP_WIDTH-1:0];
    sig_all_zero        = ~|sig_field[SIG_WIDTH-1:0];
    decode_found        = 1'b0;
    decode_shift        = 32'sd0;

    if (exp_all_one == 1'b1)
    begin
      if ((IEEE_COMPLIANCE == 0) || (sig_all_zero == 1'b1))
      begin
        inf_value       = 1'b1;
      end
      else
      begin
        sign_value      = 1'b0;
        nan_value       = 1'b1;
        invalid_value   = 1'b1;
      end
    end
    else if (exp_all_zero == 1'b1)
    begin
      if ((sig_all_zero == 1'b1) || (IEEE_COMPLIANCE == 0))
      begin
        zero_value      = 1'b1;
      end
      else
      begin
        exp_value       = EXP_MIN;
        sig_value       = {1'b0, sig_field, {GUARD_BITS{1'b0}}};
        for (decode_idx = 0; decode_idx < (SIG_WIDTH + 1); decode_idx = decode_idx + 1)
        begin : DECODE_NORMALIZE_LOOP
          if ((decode_found == 1'b0) &&
              (sig_value[INT_SIG_WIDTH-1-decode_idx] == 1'b1))
          begin
            decode_found     = 1'b1;
            decode_shift     = decode_idx;
          end
        end
        sig_value       = sig_value << decode_shift;
        exp_value       = exp_value - $signed(decode_shift[INT_EXP_WIDTH-1:0]);
      end
    end
    else
    begin
      exp_value         = $signed({{(INT_EXP_WIDTH-EXP_WIDTH){1'b0}}, exp_field});
      exp_value         = exp_value - EXP_BIAS;
      sig_value         = {1'b1, sig_field, {GUARD_BITS{1'b0}}};
    end

    decode_fp           = {sign_value, exp_value, sig_value, zero_value,
                              inf_value, nan_value, invalid_value, inexact_value};
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Extended-Precision Floating-Point Add Function
// ---------------------------------------------------------------------------------------------------------------------
function [NODE_WIDTH-1:0] add_extended;
  input            [NODE_WIDTH-1:0]              a_node;
  input            [NODE_WIDTH-1:0]              b_node;
  input            [2:0]                         rnd_value;
  reg                                            a_sign;
  reg signed       [INT_EXP_WIDTH-1:0]           a_exp;
  reg              [INT_SIG_WIDTH-1:0]           a_sig;
  reg                                            a_zero;
  reg                                            a_inf;
  reg                                            a_nan;
  reg                                            a_invalid;
  reg                                            a_inexact;
  reg                                            b_sign;
  reg signed       [INT_EXP_WIDTH-1:0]           b_exp;
  reg              [INT_SIG_WIDTH-1:0]           b_sig;
  reg                                            b_zero;
  reg                                            b_inf;
  reg                                            b_nan;
  reg                                            b_invalid;
  reg                                            b_inexact;
  reg                                            z_sign_value;
  reg signed       [INT_EXP_WIDTH-1:0]           z_exp_value;
  reg              [INT_SIG_WIDTH-1:0]           z_sig_value;
  reg                                            z_zero_value;
  reg                                            z_inf_value;
  reg                                            z_nan_value;
  reg                                            z_invalid_value;
  reg                                            z_inexact_value;
  reg                                            large_sign;
  reg signed       [INT_EXP_WIDTH-1:0]           large_exp;
  reg              [EXT_WORK_WIDTH-1:0]          large_sig_ext;
  reg              [EXT_WORK_WIDTH-1:0]          small_sig_ext;
  reg              [EXT_WORK_WIDTH-1:0]          small_sig_aligned;
  reg              [EXT_WORK_WIDTH:0]            addsub_work;
  reg              [EXT_WORK_WIDTH-1:0]          norm_work;
  reg              [INT_SIG_WIDTH-1:0]           sig_pre;
  reg              [INT_SIG_WIDTH:0]             sig_inc;
  reg                                            guard_bit;
  reg                                            round_bit;
  reg                                            sticky_bit;
  reg                                            round_up;
  reg                                            norm_found;
  integer                                        exp_diff;
  integer                                        norm_idx;
  integer                                        norm_shift;
  begin
    a_sign              = a_node[NODE_SIGN_IDX];
    a_exp               = a_node[NODE_EXP_MSB:NODE_EXP_LSB];
    a_sig               = a_node[NODE_SIG_MSB:NODE_SIG_LSB];
    a_zero              = a_node[NODE_ZERO_IDX];
    a_inf               = a_node[NODE_INF_IDX];
    a_nan               = a_node[NODE_NAN_IDX];
    a_invalid           = a_node[NODE_INVALID_IDX];
    a_inexact           = a_node[NODE_INEXACT_IDX];
    b_sign              = b_node[NODE_SIGN_IDX];
    b_exp               = b_node[NODE_EXP_MSB:NODE_EXP_LSB];
    b_sig               = b_node[NODE_SIG_MSB:NODE_SIG_LSB];
    b_zero              = b_node[NODE_ZERO_IDX];
    b_inf               = b_node[NODE_INF_IDX];
    b_nan               = b_node[NODE_NAN_IDX];
    b_invalid           = b_node[NODE_INVALID_IDX];
    b_inexact           = b_node[NODE_INEXACT_IDX];
    z_sign_value        = 1'b0;
    z_exp_value         = {INT_EXP_WIDTH{1'b0}};
    z_sig_value         = {INT_SIG_WIDTH{1'b0}};
    z_zero_value        = 1'b0;
    z_inf_value         = 1'b0;
    z_nan_value         = 1'b0;
    z_invalid_value     = a_invalid | b_invalid;
    z_inexact_value     = a_inexact | b_inexact;
    large_sign          = 1'b0;
    large_exp           = {INT_EXP_WIDTH{1'b0}};
    large_sig_ext       = {EXT_WORK_WIDTH{1'b0}};
    small_sig_ext       = {EXT_WORK_WIDTH{1'b0}};
    small_sig_aligned   = {EXT_WORK_WIDTH{1'b0}};
    addsub_work         = {(EXT_WORK_WIDTH+1){1'b0}};
    norm_work           = {EXT_WORK_WIDTH{1'b0}};
    sig_pre             = {INT_SIG_WIDTH{1'b0}};
    sig_inc             = {(INT_SIG_WIDTH+1){1'b0}};
    guard_bit           = 1'b0;
    round_bit           = 1'b0;
    sticky_bit          = 1'b0;
    round_up            = 1'b0;
    norm_found          = 1'b0;
    exp_diff            = 32'sd0;
    norm_shift          = 32'sd0;

    if ((a_nan == 1'b1) || (b_nan == 1'b1))
    begin
      z_nan_value       = 1'b1;
      z_invalid_value   = 1'b1;
    end
    else if ((a_inf == 1'b1) && (b_inf == 1'b1))
    begin
      if (a_sign != b_sign)
      begin
        z_nan_value     = 1'b1;
        z_invalid_value = 1'b1;
      end
      else
      begin
        z_sign_value    = a_sign;
        z_inf_value     = 1'b1;
      end
    end
    else if (a_inf == 1'b1)
    begin
      z_sign_value      = a_sign;
      z_inf_value       = 1'b1;
    end
    else if (b_inf == 1'b1)
    begin
      z_sign_value      = b_sign;
      z_inf_value       = 1'b1;
    end
    else if ((a_zero == 1'b1) && (b_zero == 1'b1))
    begin
      z_sign_value      = (a_sign & b_sign) |
                              ((rnd_value == RND_NEG_INF) & (a_sign ^ b_sign));
      z_zero_value      = 1'b1;
    end
    else if (a_zero == 1'b1)
    begin
      z_sign_value      = b_sign;
      z_exp_value       = b_exp;
      z_sig_value       = b_sig;
      z_zero_value      = b_zero;
    end
    else if (b_zero == 1'b1)
    begin
      z_sign_value      = a_sign;
      z_exp_value       = a_exp;
      z_sig_value       = a_sig;
      z_zero_value      = a_zero;
    end
    else
    begin
      if (($signed(a_exp) > $signed(b_exp)) ||
          (($signed(a_exp) == $signed(b_exp)) && (a_sig >= b_sig)))
      begin
        large_sign      = a_sign;
        large_exp       = a_exp;
        large_sig_ext   = {a_sig, 3'b000};
        small_sig_ext   = {b_sig, 3'b000};
        exp_diff        = $signed(a_exp) - $signed(b_exp);
      end
      else
      begin
        large_sign      = b_sign;
        large_exp       = b_exp;
        large_sig_ext   = {b_sig, 3'b000};
        small_sig_ext   = {a_sig, 3'b000};
        exp_diff        = $signed(b_exp) - $signed(a_exp);
      end

      small_sig_aligned = shift_ext_right_jam(small_sig_ext, exp_diff);
      z_sign_value      = large_sign;
      z_exp_value       = large_exp;

      if (a_sign == b_sign)
      begin
        addsub_work     = {1'b0, large_sig_ext} + {1'b0, small_sig_aligned};
        if (addsub_work[EXT_WORK_WIDTH] == 1'b1)
        begin
          norm_work     = addsub_work[EXT_WORK_WIDTH:1];
          norm_work[0]  = norm_work[0] | addsub_work[0];
          z_exp_value   = large_exp + EXP_ONE;
        end
        else
        begin
          norm_work     = addsub_work[EXT_WORK_WIDTH-1:0];
        end
      end
      else
      begin
        addsub_work     = {1'b0, large_sig_ext} - {1'b0, small_sig_aligned};
        norm_work       = addsub_work[EXT_WORK_WIDTH-1:0];
        for (norm_idx = 0; norm_idx < EXT_WORK_WIDTH; norm_idx = norm_idx + 1)
        begin : ADD_NORMALIZE_LOOP
          if ((norm_found == 1'b0) &&
              (norm_work[EXT_WORK_WIDTH-1-norm_idx] == 1'b1))
          begin
            norm_found  = 1'b1;
            norm_shift  = norm_idx;
          end
        end
        norm_work       = norm_work << norm_shift;
        z_exp_value     = z_exp_value - $signed(norm_shift[INT_EXP_WIDTH-1:0]);
      end

      if (|norm_work[EXT_WORK_WIDTH-1:0] == 1'b0)
      begin
        z_sign_value    = (rnd_value == RND_NEG_INF);
        z_exp_value     = {INT_EXP_WIDTH{1'b0}};
        z_sig_value     = {INT_SIG_WIDTH{1'b0}};
        z_zero_value    = 1'b1;
      end
      else
      begin
        sig_pre         = norm_work[EXT_WORK_WIDTH-1:3];
        guard_bit       = norm_work[2];
        round_bit       = norm_work[1];
        sticky_bit      = norm_work[0];
        round_up        = guard_bit & (round_bit | sticky_bit | sig_pre[0]);
        sig_inc         = {1'b0, sig_pre} + {{INT_SIG_WIDTH{1'b0}}, round_up};
        z_inexact_value = z_inexact_value | guard_bit | round_bit | sticky_bit;
        if (sig_inc[INT_SIG_WIDTH] == 1'b1)
        begin
          z_sig_value   = sig_inc[INT_SIG_WIDTH:1];
          z_exp_value   = z_exp_value + EXP_ONE;
        end
        else
        begin
          z_sig_value   = sig_inc[INT_SIG_WIDTH-1:0];
        end
      end
    end

    add_extended        = {z_sign_value, z_exp_value, z_sig_value, z_zero_value,
                               z_inf_value, z_nan_value, z_invalid_value, z_inexact_value};
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Final Target-Format Round and Pack Function
// ---------------------------------------------------------------------------------------------------------------------
function [RESULT_WIDTH-1:0] pack_final;
  input            [NODE_WIDTH-1:0]              input_node;
  input            [2:0]                         rnd_value;
  reg                                            sign_value;
  reg signed       [INT_EXP_WIDTH-1:0]           exp_value;
  reg              [INT_SIG_WIDTH-1:0]           sig_value;
  reg                                            zero_value;
  reg                                            inf_value;
  reg                                            nan_value;
  reg                                            invalid_value;
  reg                                            inexact_value;
  reg              [FP_WIDTH-1:0]                z_value;
  reg              [7:0]                         status_value;
  reg              [PACK_WIDTH-1:0]              pack_work;
  reg              [TARGET_SIG_WIDTH-1:0]        sig_pre;
  reg              [TARGET_SIG_WIDTH:0]          sig_inc;
  reg              [TARGET_SIG_WIDTH-1:0]        sig_round;
  reg              [EXP_WIDTH-1:0]               exp_field;
  reg signed       [INT_EXP_WIDTH-1:0]           exp_biased;
  reg                                            guard_bit;
  reg                                            round_bit;
  reg                                            sticky_bit;
  reg                                            discarded_bit;
  reg                                            round_up;
  reg                                            subnormal_path;
  reg                                            overflow_to_inf;
  integer                                        den_shift;
  begin
    sign_value          = input_node[NODE_SIGN_IDX];
    exp_value           = input_node[NODE_EXP_MSB:NODE_EXP_LSB];
    sig_value           = input_node[NODE_SIG_MSB:NODE_SIG_LSB];
    zero_value          = input_node[NODE_ZERO_IDX];
    inf_value           = input_node[NODE_INF_IDX];
    nan_value           = input_node[NODE_NAN_IDX];
    invalid_value       = input_node[NODE_INVALID_IDX];
    inexact_value       = input_node[NODE_INEXACT_IDX];
    z_value             = {FP_WIDTH{1'b0}};
    status_value        = 8'b00000000;
    pack_work           = {PACK_WIDTH{1'b0}};
    sig_pre             = {TARGET_SIG_WIDTH{1'b0}};
    sig_inc             = {(TARGET_SIG_WIDTH+1){1'b0}};
    sig_round           = {TARGET_SIG_WIDTH{1'b0}};
    exp_field           = {EXP_WIDTH{1'b0}};
    exp_biased          = {INT_EXP_WIDTH{1'b0}};
    guard_bit           = 1'b0;
    round_bit           = 1'b0;
    sticky_bit          = 1'b0;
    discarded_bit       = 1'b0;
    round_up            = 1'b0;
    subnormal_path      = 1'b0;
    overflow_to_inf     = 1'b0;
    den_shift           = 32'sd0;
    status_value[2]     = invalid_value;
    status_value[5]     = inexact_value;

    if (nan_value == 1'b1)
    begin
      if (IEEE_COMPLIANCE == 1)
      begin
        z_value         = {1'b0, {EXP_WIDTH{1'b1}}, {(SIG_WIDTH-1){1'b0}}, 1'b1};
      end
      else
      begin
        z_value         = {1'b0, {EXP_WIDTH{1'b1}}, 1'b1, {(SIG_WIDTH-1){1'b0}}};
      end
      status_value[2]   = 1'b1;
    end
    else if (inf_value == 1'b1)
    begin
      z_value           = {sign_value, {EXP_WIDTH{1'b1}}, {SIG_WIDTH{1'b0}}};
      status_value[1]   = 1'b1;
    end
    else if (zero_value == 1'b1)
    begin
      z_value           = {sign_value, {(FP_WIDTH-1){1'b0}}};
      status_value[0]   = 1'b1;
    end
    else if ($signed(exp_value) > $signed(EXP_MAX))
    begin
      case (rnd_value)
        RND_NEAREST_EVEN: overflow_to_inf = 1'b1;
        RND_ZERO:         overflow_to_inf = 1'b0;
        RND_POS_INF:      overflow_to_inf = ~sign_value;
        RND_NEG_INF:      overflow_to_inf = sign_value;
        default:          overflow_to_inf = 1'b1;
      endcase
      if (overflow_to_inf == 1'b1)
      begin
        z_value         = {sign_value, {EXP_WIDTH{1'b1}}, {SIG_WIDTH{1'b0}}};
        status_value[1] = 1'b1;
      end
      else
      begin
        z_value         = {sign_value, {{(EXP_WIDTH-1){1'b1}}, 1'b0}, {SIG_WIDTH{1'b1}}};
      end
      status_value[4]   = 1'b1;
      status_value[5]   = 1'b1;
    end
    else if (($signed(exp_value) < $signed(EXP_MIN)) && (IEEE_COMPLIANCE == 0))
    begin
      z_value           = {sign_value, {(FP_WIDTH-1){1'b0}}};
      status_value[0]   = 1'b1;
      status_value[3]   = 1'b1;
      status_value[5]   = 1'b1;
    end
    else
    begin
      pack_work         = {sig_value, 3'b000};
      if ($signed(exp_value) < $signed(EXP_MIN))
      begin
        subnormal_path  = 1'b1;
        den_shift       = $signed(EXP_MIN) - $signed(exp_value);
        pack_work       = shift_pack_right_jam(pack_work, den_shift);
        exp_value       = EXP_MIN;
        status_value[3] = 1'b1;
      end

      sig_pre           = pack_work[PACK_WIDTH-1 -: TARGET_SIG_WIDTH];
      guard_bit         = pack_work[GUARD_BITS+2];
      round_bit         = pack_work[GUARD_BITS+1];
      sticky_bit        = |pack_work[GUARD_BITS:0];
      discarded_bit     = guard_bit | round_bit | sticky_bit;

      case (rnd_value)
        RND_NEAREST_EVEN:
        begin
          round_up      = guard_bit & (round_bit | sticky_bit | sig_pre[0]);
        end
        RND_ZERO:
        begin
          round_up      = 1'b0;
        end
        RND_POS_INF:
        begin
          round_up      = (~sign_value) & discarded_bit;
        end
        RND_NEG_INF:
        begin
          round_up      = sign_value & discarded_bit;
        end
        default:
        begin
          round_up      = 1'b0;
        end
      endcase

      sig_inc           = {1'b0, sig_pre} + {{TARGET_SIG_WIDTH{1'b0}}, round_up};
      status_value[5]   = status_value[5] | discarded_bit;
      if (sig_inc[TARGET_SIG_WIDTH] == 1'b1)
      begin
        sig_round       = sig_inc[TARGET_SIG_WIDTH:1];
        exp_value       = exp_value + EXP_ONE;
      end
      else
      begin
        sig_round       = sig_inc[TARGET_SIG_WIDTH-1:0];
      end

      if ($signed(exp_value) > $signed(EXP_MAX))
      begin
        case (rnd_value)
          RND_NEAREST_EVEN: overflow_to_inf = 1'b1;
          RND_ZERO:         overflow_to_inf = 1'b0;
          RND_POS_INF:      overflow_to_inf = ~sign_value;
          RND_NEG_INF:      overflow_to_inf = sign_value;
          default:          overflow_to_inf = 1'b1;
        endcase
        if (overflow_to_inf == 1'b1)
        begin
          z_value       = {sign_value, {EXP_WIDTH{1'b1}}, {SIG_WIDTH{1'b0}}};
          status_value[1]    = 1'b1;
        end
        else
        begin
          z_value       = {sign_value, {{(EXP_WIDTH-1){1'b1}}, 1'b0}, {SIG_WIDTH{1'b1}}};
        end
        status_value[4] = 1'b1;
        status_value[5] = 1'b1;
      end
      else if ((subnormal_path == 1'b1) && (sig_round[TARGET_SIG_WIDTH-1] == 1'b0))
      begin
        z_value         = {sign_value, {EXP_WIDTH{1'b0}}, sig_round[SIG_WIDTH-1:0]};
        if (|sig_round[SIG_WIDTH-1:0] == 1'b0)
        begin
          status_value[0]    = 1'b1;
        end
      end
      else
      begin
        exp_biased      = exp_value + EXP_BIAS;
        exp_field       = exp_biased[EXP_WIDTH-1:0];
        z_value         = {sign_value, exp_field, sig_round[SIG_WIDTH-1:0]};
      end
    end

    pack_final          = {status_value, z_value};
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Parameter Guards
// ---------------------------------------------------------------------------------------------------------------------
initial
begin : PARAM_GUARD_PROC
  if ((LANE_NUM < 2) || (LANE_NUM > 64))
  begin
    $error("CBB_SIMD_FP_SUM_RED: LANE_NUM must be in [2, 64]");
    $finish;
  end
  else if ((SIG_WIDTH < 1) || (SIG_WIDTH > 52))
  begin
    $error("CBB_SIMD_FP_SUM_RED: SIG_WIDTH must be in [1, 52]");
    $finish;
  end
  else if ((EXP_WIDTH < 2) || (EXP_WIDTH > 11))
  begin
    $error("CBB_SIMD_FP_SUM_RED: EXP_WIDTH must be in [2, 11]");
    $finish;
  end
  else if ((IEEE_COMPLIANCE != 0) && (IEEE_COMPLIANCE != 1) && (IEEE_COMPLIANCE != 3))
  begin
    $error("CBB_SIMD_FP_SUM_RED: IEEE_COMPLIANCE must be 0, 1, or 3");
    $finish;
  end
end

always @(*)
begin : RND_GUARD_PROC
  if (rnd[2] == 1'b1)
  begin
    $error("CBB_SIMD_FP_SUM_RED: rnd uses reserved encoding %b", rnd[2:0]);
  end
  else
  begin
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Pipeline Stage 0: Input Decode
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (leaf_idx = 0; leaf_idx < LANE_NUM; leaf_idx = leaf_idx + 1)
  begin : LEAF_INPUT_LOOP
    always @(posedge clk)
    begin : LEAF_DATA_PROC
      tree_data[leaf_idx]    <= decode_fp(data_i[(leaf_idx*FP_WIDTH)+:FP_WIDTH]);
    end
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Pipeline Stages 1..TREE_LEVELS: Levelized Extended-Precision Addition Tree
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (tree_level_idx = 1; tree_level_idx <= TREE_LEVELS; tree_level_idx = tree_level_idx + 1)
  begin : TREE_LEVEL_LOOP
    for (tree_node_idx = 0;
         tree_node_idx < ((LANE_NUM + (1 << tree_level_idx) - 1) >> tree_level_idx);
         tree_node_idx = tree_node_idx + 1)
    begin : TREE_NODE_LOOP
      if (((2*tree_node_idx)+1) <
          ((LANE_NUM + (1 << (tree_level_idx-1)) - 1) >> (tree_level_idx-1)))
      begin : PAIRED_NODE_BRANCH
        always @(posedge clk)
        begin : TREE_ADD_DATA_PROC
          tree_data[(tree_level_idx*LANE_NUM)+tree_node_idx] <=
            add_extended(tree_data[((tree_level_idx-1)*LANE_NUM)+(2*tree_node_idx)],
                         tree_data[((tree_level_idx-1)*LANE_NUM)+(2*tree_node_idx)+1],
                         rnd_pipe[tree_level_idx-1]);
        end
      end
      else
      begin : UNPAIRED_NODE_BRANCH
        always @(posedge clk)
        begin : TREE_BYPASS_DATA_PROC
          tree_data[(tree_level_idx*LANE_NUM)+tree_node_idx] <=
            tree_data[((tree_level_idx-1)*LANE_NUM)+(2*tree_node_idx)];
        end
      end
    end
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Rounding-Mode and Pipeline-Live Alignment
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : RND_INPUT_PROC
  if (rst_n == 1'b0)
    rnd_pipe[0]         <= RND_NEAREST_EVEN;
  else
    rnd_pipe[0]         <= rnd[2:0];
end

always @(posedge clk or negedge rst_n)
begin : LIVE_INPUT_PROC
  if (rst_n == 1'b0)
    live_pipe[0]        <= 1'b0;
  else
    live_pipe[0]        <= 1'b1;
end

generate
  for (ctrl_idx = 1; ctrl_idx <= TREE_LEVELS; ctrl_idx = ctrl_idx + 1)
  begin : CTRL_PIPE_LOOP
    always @(posedge clk or negedge rst_n)
    begin : RND_PIPE_PROC
      if (rst_n == 1'b0)
        rnd_pipe[ctrl_idx]   <= RND_NEAREST_EVEN;
      else
        rnd_pipe[ctrl_idx]   <= rnd_pipe[ctrl_idx-1];
    end

    always @(posedge clk or negedge rst_n)
    begin : LIVE_PIPE_PROC
      if (rst_n == 1'b0)
        live_pipe[ctrl_idx]  <= 1'b0;
      else
        live_pipe[ctrl_idx]  <= live_pipe[ctrl_idx-1];
    end
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Final Pipeline Stage: Target-Format Rounding and Packing
// ---------------------------------------------------------------------------------------------------------------------
assign result_comb      = pack_final(tree_data[TREE_ROOT_IDX], rnd_pipe[TREE_LEVELS]);
assign z_comb           = result_comb[FP_WIDTH-1:0];
assign status_comb      = result_comb[RESULT_WIDTH-1:FP_WIDTH];

always @(posedge clk or negedge rst_n)
begin : Z_OUTPUT_PROC
  if (rst_n == 1'b0)
    z_reg               <= {FP_WIDTH{1'b0}};
  else if (live_pipe[TREE_LEVELS] == 1'b1)
    z_reg               <= z_comb;
  else
    z_reg               <= {FP_WIDTH{1'b0}};
end

always @(posedge clk or negedge rst_n)
begin : STATUS_OUTPUT_PROC
  if (rst_n == 1'b0)
    status_reg          <= 8'b00000000;
  else if (live_pipe[TREE_LEVELS] == 1'b1)
    status_reg          <= status_comb;
  else
    status_reg          <= 8'b00000000;
end

assign z                = z_reg;
assign status           = status_reg;

endmodule
`endif
// =====================================================================================================================
// Modified history
// =====================================================================================================================
// 2026/09/10  v1.3  Added LANE_NUM 2-to-64 support with registered bypass for each unpaired tree node.
// 2026/09/01  v1.2  Added explicit input, per-tree-level, and final-pack pipeline stages; renamed clock port to clk.
// 2026/08/31  v1.1  Refactored to one standard-compliant module with local arithmetic functions.
// 2026/08/28  v1.0  Initial SIMD floating-point sum reduction implementation.
// =====================================================================================================================
