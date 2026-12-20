// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-08
// Description  : cbb_simd_fp_pack_lane.v - single-lane floating-point precision down-converter.
//                Narrows one HI operand to one LO operand (FP32/FP16/BF16/FP8 E4M3/E5M2
//                matrix) with 5 rounding modes + default truncation.  Purely combinational
//                and lane-decoupled, so CBB_SIMD_FP_PACK replicates it once per lane.
// =====================================================================================================================


`ifndef CBB_SIMD_FP_PACK_LANE_V
`define CBB_SIMD_FP_PACK_LANE_V
module CBB_SIMD_FP_PACK_LANE
   #(
    // Format is fixed at elaboration, not selectable by a runtime port.
    parameter SRC_SIG_WIDTH                         = 23,                         // Source mantissa width (FP32)
    parameter SRC_EXP_WIDTH                         = 8,                          // Source exponent width (FP32)
    parameter DST_SIG_WIDTH                         = 7,                          // Target mantissa width (BF16)
    parameter DST_EXP_WIDTH                         = 8                           // Target exponent width (BF16)
    )
    (
    input          [SRC_SIG_WIDTH+SRC_EXP_WIDTH:0]  data_i,                        // Single-lane source FP operand
    input          [2:0]                            rnd_i,                         // Rounding mode (5 codes + RZ)
    output         [DST_SIG_WIDTH+DST_EXP_WIDTH:0]  z_o,                           // Single-lane target FP operand
    output         [7:0]                            status_o                       // 8-bit status of this lane
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------
localparam SRC_TOTAL                                = SRC_SIG_WIDTH + SRC_EXP_WIDTH + 1;
localparam DST_TOTAL                                = DST_SIG_WIDTH + DST_EXP_WIDTH + 1;
localparam SRC_SIG_EXT                              = SRC_SIG_WIDTH + 1;          // Significand width (with hidden bit)
localparam DST_SIG_EXT                              = DST_SIG_WIDTH + 1;
localparam DROP_BITS                                = SRC_SIG_EXT - DST_SIG_EXT;
localparam SRC_BIAS                                 = (2 ** (SRC_EXP_WIDTH - 1)) - 1;
localparam DST_BIAS                                 = (2 ** (DST_EXP_WIDTH - 1)) - 1;
localparam EXP_INT_W                                = ((SRC_EXP_WIDTH > DST_EXP_WIDTH) ?
                                                       SRC_EXP_WIDTH : DST_EXP_WIDTH) + 2;
// LZC field width: the counter only reaches 0..SRC_SIG_EXT, so it has no always-zero MSBs.
localparam        LZC_W                             = $clog2(SRC_SIG_EXT + 1);

localparam integer BIAS_DELTA_INT                   = DST_BIAS - SRC_BIAS;
localparam signed [EXP_INT_W-1:0] BIAS_DELTA        = BIAS_DELTA_INT[EXP_INT_W-1:0];
localparam        [EXP_INT_W-1:0] BIAS_DELTA_BITS   = BIAS_DELTA;
localparam        [EXP_INT_W-1:0] ONE_CONST         = {{(EXP_INT_W-1){1'b0}}, 1'b1};
localparam        [EXP_INT_W-1:0] EINF_CONST        = {{(EXP_INT_W-DST_EXP_WIDTH){1'b0}},
                                                      {DST_EXP_WIDTH{1'b1}}};

// Overflow threshold: exp_final reaching EINF is the Inf/NaN encoding, so overflow tests
// exp_final > EINF-1 (i.e. >= EINF).
localparam        [EXP_INT_W-1:0] EINF_OVER_THRESH  = EINF_CONST - {{(EXP_INT_W-1){1'b0}}, 1'b1};

localparam RND_RNE                                  = 3'b000;                     // Round to nearest even
localparam RND_RPI                                  = 3'b010;                     // Round toward +infinity
localparam RND_RNI                                  = 3'b011;                     // Round toward -infinity
localparam RND_RNA                                  = 3'b100;                     // Round to nearest, ties away
localparam RND_RNO                                  = 3'b101;                     // Round to nearest odd

// ---------------------------------------------------------------------------------------------------------------------
// count_lz - leading zero count of source significand (0..SRC_SIG_EXT)
// Scans LSB->MSB; returns SRC_SIG_EXT for an all-zero operand.
// ---------------------------------------------------------------------------------------------------------------------
function integer count_lz;
    input [SRC_SIG_EXT-1:0] din;
    integer i;
    integer pos;
    begin
        pos              = 0;
        for (i = 0; i < SRC_SIG_EXT; i = i + 1)
        begin
            if (din[i] == 1'b1)
                pos      = i;
        end
        if (|din == 1'b1)
            count_lz     = SRC_SIG_EXT - 1 - pos;
        else
            count_lz     = SRC_SIG_EXT;
    end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Single-Lane Conversion Datapath
// ---------------------------------------------------------------------------------------------------------------------
// ---- Operand decomposition and classification ----
wire                                       sign;
wire       [SRC_EXP_WIDTH-1:0]             exp;
wire       [SRC_SIG_WIDTH-1:0]             man;
wire                                       exp_zero;
wire                                       exp_all1;
wire                                       man_zero;
wire                                       is_zero;
wire                                       is_denorm;
wire                                       is_inf;
wire                                       is_nan;
wire       [SRC_SIG_EXT-1:0]               sig_eff;
wire       [LZC_W-1:0]                     lzc_cnt;
wire       [SRC_SIG_EXT-1:0]               sig_norm;
wire       [EXP_INT_W-1:0]                 exp_denorm;
wire       [EXP_INT_W-1:0]                 lzc_cnt_wide;
wire signed [EXP_INT_W-1:0]                exp_eff_signed;

// ---- Exponent datapath ----
wire       [EXP_INT_W:0]                   exp_dst_wide;
wire       [EXP_INT_W-1:0]                 exp_dst_low;
wire       [EXP_INT_W:0]                   exp_inc_wide;
wire       [EXP_INT_W-1:0]                 exp_inc_low;
wire       [EXP_INT_W-1:0]                 exp_final;

// ---- Significand rounding datapath ----
wire       [DST_SIG_EXT-1:0]               kept_raw;
wire       [DROP_BITS-1:0]                 discarded;
wire                                       guard_bit;
wire                                       round_bit;
wire                                       sticky_bit;
wire                                       inexact;
wire                                       lsb_bit;
wire                                       round_up;
//VCS coverage off
wire       [DST_SIG_EXT-1:0]               round_up_vec;
//VCS coverage on
wire       [DST_SIG_EXT:0]                 sig_add_wide;
wire       [DST_SIG_EXT-1:0]               sig_rounded;
wire                                       sig_carry;

wire                                       underflow;
wire                                       overflow;

// ---- Result packing ----
wire       [DST_TOTAL-1:0]                 result_normal;
reg        [DST_TOTAL-1:0]                 data_lane;
reg        [7:0]                           status_int;

assign sign                                = data_i[SRC_TOTAL-1];
assign exp                                 = data_i[SRC_SIG_WIDTH+SRC_EXP_WIDTH-1:SRC_SIG_WIDTH];
assign man                                 = data_i[SRC_SIG_WIDTH-1:0];

assign exp_zero                            = (exp == {SRC_EXP_WIDTH{1'b0}});
assign exp_all1                            = (exp == {SRC_EXP_WIDTH{1'b1}});
assign man_zero                            = (man == {SRC_SIG_WIDTH{1'b0}});
assign is_zero                             = exp_zero & man_zero;
assign is_denorm                           = exp_zero & (~man_zero);
assign is_inf                              = exp_all1 & man_zero;
assign is_nan                              = exp_all1 & (~man_zero);

// ---- Significand normalization (normal: hidden=1, denormal: shift to hidden=1) ----
assign sig_eff                             = {(~exp_zero), man};
assign lzc_cnt                             = count_lz(sig_eff);
assign sig_norm                            = sig_eff << lzc_cnt;

// lzc_cnt_wide: value-preserving zero extension, so the subtract has no implicit truncation.
assign lzc_cnt_wide                        = {{(EXP_INT_W-LZC_W){1'b0}}, lzc_cnt};
assign exp_denorm                          = ONE_CONST - lzc_cnt_wide;
assign exp_eff_signed                      = (exp_zero == 1'b1) ?
                                             exp_denorm :
                                             {{(EXP_INT_W-SRC_EXP_WIDTH){1'b0}}, exp};

// Exponent bias: exp_eff_signed + (dst_bias - src_bias), signed
assign exp_dst_wide = {exp_eff_signed[EXP_INT_W-1], exp_eff_signed} +
                      {BIAS_DELTA_BITS[EXP_INT_W-1], BIAS_DELTA_BITS};

assign exp_dst_low                          = exp_dst_wide[EXP_INT_W-1:0];

// Exponent +1 on rounding carry
assign exp_inc_wide = {exp_dst_low[EXP_INT_W-1], exp_dst_low} +
                      {{EXP_INT_W{1'b0}}, 1'b1};

assign exp_inc_low                          = exp_inc_wide[EXP_INT_W-1:0];
assign exp_final                            = (sig_carry == 1'b1) ?
                                             exp_inc_low : exp_dst_low;

// ---- Significand rounding ----
assign kept_raw                             = sig_norm[SRC_SIG_EXT-1 -: DST_SIG_EXT];
assign discarded                            = sig_norm[DROP_BITS-1:0];
assign guard_bit                            = discarded[DROP_BITS-1];
assign round_bit                            = (DROP_BITS >= 2) ?
                                             discarded[DROP_BITS-2] : 1'b0;
assign sticky_bit                           = (DROP_BITS >= 3) ?
                                             |discarded[DROP_BITS-3:0] : 1'b0;
assign lsb_bit                              = kept_raw[0];
assign inexact                              = |discarded;

assign round_up                             = ((rnd_i == RND_RNE) & guard_bit &
                                              (round_bit | sticky_bit | lsb_bit)) |
                                             ((rnd_i == RND_RPI) & (~sign) & inexact) |
                                             ((rnd_i == RND_RNI) & sign & inexact) |
                                             ((rnd_i == RND_RNA) & guard_bit) |
                                             ((rnd_i == RND_RNO) & guard_bit &
                                              (round_bit | sticky_bit | (~lsb_bit)));

//VCS coverage off
assign round_up_vec                          = {{(DST_SIG_EXT-1){1'b0}}, round_up};
//VCS coverage on

assign sig_add_wide = {1'b0, kept_raw} + {1'b0, round_up_vec};
assign sig_carry   = sig_add_wide[DST_SIG_EXT];

assign sig_rounded                           = sig_add_wide[DST_SIG_EXT-1:0];

// Range checks: exp_final < 1 or > EINF-1
assign underflow = ($signed(exp_final) < $signed(ONE_CONST));
assign overflow  = ($signed(exp_final) > $signed(EINF_OVER_THRESH));

// ---- Result packing ----
assign result_normal                         = {sign,
                                              exp_final[DST_EXP_WIDTH-1:0],
                                              sig_rounded[DST_SIG_WIDTH-1:0]};
always @(*)
begin : DATA_PROC
    data_lane = result_normal;
    if (is_nan == 1'b1)
        data_lane = {sign, {DST_EXP_WIDTH{1'b1}},
                     {1'b1, {(DST_SIG_WIDTH-1){1'b0}}}};
    else if (is_inf == 1'b1)
        data_lane = {sign, {DST_EXP_WIDTH{1'b1}}, {DST_SIG_WIDTH{1'b0}}};
    else if (is_zero == 1'b1)
        data_lane = {sign, {DST_EXP_WIDTH{1'b0}}, {DST_SIG_WIDTH{1'b0}}};
    else if (overflow == 1'b1)
        data_lane = {sign, {DST_EXP_WIDTH{1'b1}}, {DST_SIG_WIDTH{1'b0}}};
    else if (underflow == 1'b1)
        data_lane = {sign, {DST_EXP_WIDTH{1'b0}}, {DST_SIG_WIDTH{1'b0}}};
    else
    begin
        // (fallthrough: result_normal already assigned as default)
    end
end

always @(*)
begin : STATUS_PROC
    //VCS coverage off
    status_int[7] = 1'b0;
    status_int[6] = 1'b0;
    //VCS coverage on
    status_int[5] = 1'b0;
    status_int[4] = 1'b0;
    status_int[3] = 1'b0;
    //VCS coverage off
    status_int[2] = 1'b0;
    //VCS coverage on
    status_int[0] = 1'b0;
    if (is_nan == 1'b1)
        status_int[6] = 1'b0;
    else if (is_inf == 1'b1)
        status_int[6] = 1'b1;
    else if (is_zero == 1'b1)
        status_int[0] = 1'b1;
    else if (overflow == 1'b1)
    begin
        status_int[6] = 1'b1;
        status_int[5] = 1'b1;
        status_int[4] = 1'b1;
    end
    else if (underflow == 1'b1)
    begin
        status_int[5] = 1'b1;
        status_int[3] = 1'b1;
        status_int[0] = 1'b1;
    end
    else
        status_int[5] = inexact;
    // status[1] (denormal_in) must not be set when input is +0/-0 (is_zero has priority).
    status_int[1] = is_denorm & ~is_zero;
end

assign z_o                                         = data_lane;
assign status_o                                    = status_int;

endmodule
`endif // CBB_SIMD_FP_PACK_LANE_V
// =====================================================================================================================
// End
// =====================================================================================================================
