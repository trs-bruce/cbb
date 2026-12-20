// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-08
// Description  : cbb_simd_fp_unpack_lane.v - single-lane floating-point precision up-converter.
//                Widens one LO operand to one HI operand with NO rounding (exact
//                bit-extension): bias adjust, FP classification, denormal normalization and
//                mantissa zero-pad.  Range-check is gated by RANGE_SHRINK.  Purely
//                combinational and lane-decoupled, so CBB_SIMD_FP_UNPACK replicates it per lane.
// =====================================================================================================================


`ifndef CBB_SIMD_FP_UNPACK_LANE_V
`define CBB_SIMD_FP_UNPACK_LANE_V
module CBB_SIMD_FP_UNPACK_LANE
   #(
    // Format is fixed at elaboration, not selectable by a runtime port.
    parameter SRC_SIG_WIDTH                         = 10,                         // Source mantissa width (FP16)
    parameter SRC_EXP_WIDTH                         = 5,                          // Source exponent width (FP16)
    parameter DST_SIG_WIDTH                         = 23,                         // Target mantissa width (FP32)
    parameter DST_EXP_WIDTH                         = 8                           // Target exponent width (FP32)
    )
    (
    input          [SRC_SIG_WIDTH+SRC_EXP_WIDTH:0]  data_i,                        // Single-lane source FP operand
    output         [DST_SIG_WIDTH+DST_EXP_WIDTH:0]  z_o,                           // Single-lane target FP operand
    output         [7:0]                            status_o                       // 8-bit status of this lane
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------
localparam SRC_TOTAL                                = SRC_SIG_WIDTH + SRC_EXP_WIDTH + 1;
localparam DST_TOTAL                                = DST_SIG_WIDTH + DST_EXP_WIDTH + 1;
localparam SRC_SIG_EXT                              = SRC_SIG_WIDTH + 1;          // Significand width (with hidden bit)
localparam EXP_INT_W                                = ((SRC_EXP_WIDTH > DST_EXP_WIDTH) ?
                                                       SRC_EXP_WIDTH : DST_EXP_WIDTH) + 2;
// LZC field width: the counter only reaches 0..SRC_SIG_EXT, so it has no always-zero MSBs.
localparam        LZC_W                             = $clog2(SRC_SIG_EXT + 1);

localparam SRC_BIAS                                 = (2 ** (SRC_EXP_WIDTH - 1)) - 1;
localparam DST_BIAS                                 = (2 ** (DST_EXP_WIDTH - 1)) - 1;

localparam integer BIAS_DELTA_INT                   = DST_BIAS - SRC_BIAS;        // Signed (positive for pure upgrades)
localparam signed [EXP_INT_W-1:0] BIAS_DELTA        = BIAS_DELTA_INT[EXP_INT_W-1:0];
localparam        [EXP_INT_W-1:0] BIAS_DELTA_BITS   = BIAS_DELTA;
localparam        [EXP_INT_W-1:0] ONE_CONST         = {{(EXP_INT_W-1){1'b0}}, 1'b1};
localparam        [EXP_INT_W-1:0] EINF_CONST        = {{(EXP_INT_W-DST_EXP_WIDTH){1'b0}},
                                                      {DST_EXP_WIDTH{1'b1}}};   // 2^DEW - 1 == EINF encoding
// Overflow threshold for the RANGE_SHRINK compare: exp_dst_sgn reaching EINF is the
// Inf/NaN encoding, so overflow tests exp_dst_sgn > EINF-1 (i.e. >= EINF).
localparam        [EXP_INT_W-1:0] EINF_OVER_THRESH  = EINF_CONST - {{(EXP_INT_W-1){1'b0}}, 1'b1};
localparam                                          RANGE_SHRINK                  = (DST_EXP_WIDTH < SRC_EXP_WIDTH);
localparam                                          NEED_DENORM_OUT               = (BIAS_DELTA_INT < SRC_SIG_WIDTH);
// A negative denormal-mapping shift is only possible when the bias delta is negative
// (BF16->FP16, the only RANGE_SHRINK config), so right-shift logic is generated out elsewhere.
localparam                                          NEED_RIGHT_SHIFT              = (BIAS_DELTA_INT < 0);
// DENORM_MIN_SGN = target denormal grid floor: a target denormal encodes
// M * 2^(1 - DST_BIAS - DST_SIG_WIDTH) for M >= 1, so the floor is
// exp_dst_sgn = 1 - DST_SIG_WIDTH.  Below it exact up-conversion is impossible.
localparam integer        DENORM_MIN_INT              = (1 - DST_SIG_WIDTH);
localparam signed [EXP_INT_W-1:0] DENORM_MIN_SGN      = DENORM_MIN_INT[EXP_INT_W-1:0];
localparam        [EXP_INT_W-1:0] DENORM_MIN_BITS    = DENORM_MIN_SGN;
// DENORM_SHIFT_BIAS = mantissa grid offset of the denormal mapping.
localparam integer        DENORM_SHIFT_INT            = (DST_SIG_WIDTH - SRC_SIG_WIDTH - 1);
localparam signed [EXP_INT_W-1:0] DENORM_SHIFT_BIAS   = DENORM_SHIFT_INT[EXP_INT_W-1:0];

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
wire signed [EXP_INT_W-1:0]                exp_eff_signed;
wire       [EXP_INT_W-1:0]                 lzc_cnt_wide;

// ---- Exponent datapath ----
wire       [EXP_INT_W:0]                   exp_dst_wide;
wire signed [EXP_INT_W-1:0]                exp_dst_sgn;
wire       [EXP_INT_W-1:0]                 exp_final;

wire                                       underflow;
wire                                       overflow;
wire                                       to_denorm;
wire                                       lsb_aligned_o;

// ---- Mantissa zero-pad & target-denormal generation ----
// Normal source: LSB zero-pad (M_src << (DST-SRC)); denormal source: MSB zero-pad, which
// preserves the source bit positions and needs no shift.
wire       [DST_SIG_WIDTH-1:0]             man_dst_norm;
wire       [DST_SIG_WIDTH-1:0]             man_dst_denorm;

// ---- Result packing ----
wire       [DST_TOTAL-1:0]                 result_normal;
wire       [DST_TOTAL-1:0]                 result_denorm;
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

// ---- Significand normalization: shift hidden=1 to MSB ----
assign sig_eff                             = {(~exp_zero), man};
assign lzc_cnt                             = count_lz(sig_eff);
assign lzc_cnt_wide                        = {{(EXP_INT_W-LZC_W){1'b0}}, lzc_cnt};
assign sig_norm                            = sig_eff << lzc_cnt;

// Normalized exponent: normal = exp; denormal = 1 - lzc_cnt (lzc_cnt_wide keeps EXP_INT_W width).
assign exp_eff_signed                      = (exp_zero == 1'b1) ?
                                             (ONE_CONST - lzc_cnt_wide) :
                                             {{(EXP_INT_W-SRC_EXP_WIDTH){1'b0}}, exp};

// Exponent bias: exp_eff_signed + (dst_bias - src_bias), signed
assign exp_dst_wide = {exp_eff_signed[EXP_INT_W-1], exp_eff_signed} +
                      {BIAS_DELTA_BITS[EXP_INT_W-1], BIAS_DELTA_BITS};

// exp_dst_sgn: signed biased exponent in target format (normal/denormal/range checks)
assign exp_dst_sgn                          = exp_dst_wide[EXP_INT_W-1:0];

// Signed exponent comparisons
wire exp_lt_one    = ($signed(exp_dst_sgn) <  $signed(ONE_CONST));
wire exp_lt_ftz    = ($signed(exp_dst_sgn) <  $signed(DENORM_MIN_BITS));
wire exp_gt_thresh = ($signed(exp_dst_sgn) >  $signed(EINF_OVER_THRESH));

// ---- Range checks: denormal/FTZ path (config-gated) ----
generate
    if (NEED_DENORM_OUT == 1) begin : GEN_DENORM_OUT
        // FTZ when below denormal grid, or below 1 and not LSB-aligned
        assign underflow                    = exp_lt_ftz |
                                               (exp_lt_one & (~lsb_aligned_o));
        assign to_denorm                    = exp_lt_one & (~exp_lt_ftz) &
                                               lsb_aligned_o;
    end
    else begin : NO_DENORM_OUT
        assign underflow                    = 1'b0;
        assign to_denorm                    = 1'b0;
    end
endgenerate

// overflow: valid only when RANGE_SHRINK==1
assign overflow                             = (RANGE_SHRINK == 1) ?
                                             exp_gt_thresh : 1'b0;

// exp_final: biased exponent fed into result_normal (unused on under/overflow paths)
assign exp_final                            = exp_dst_sgn;

// ---- Mantissa packing ----
// result_normal: zero-pad source mantissa to target width (hidden bit not stored)
assign man_dst_norm                          = {sig_norm[SRC_SIG_WIDTH-1:0],
                                               {(DST_SIG_WIDTH >= SRC_SIG_WIDTH ?
                                                 DST_SIG_WIDTH-SRC_SIG_WIDTH : 0){1'b0}}};
// man_dst_denorm: exact-mapped target denormal mantissa (zero-extend before shifting).
wire [DST_SIG_WIDTH-1:0] sig_norm_ext;
wire signed [EXP_INT_W-1:0] denorm_shift_cnt;
wire                                       denorm_shift_neg;
assign sig_norm_ext                          = {{((DST_SIG_WIDTH > SRC_SIG_EXT) ?
                                                  (DST_SIG_WIDTH - SRC_SIG_EXT) : 0){1'b0}},
                                                sig_norm};
assign denorm_shift_cnt                      = (exp_dst_sgn +
                                               DENORM_SHIFT_BIAS);
// Negative shift: source lands below target denormal MSB (BF16 exp 103..109 -> FP16)
assign denorm_shift_neg                      = (denorm_shift_cnt[EXP_INT_W-1] == 1'b1);
// Exact denormal mapping: left shift when cnt>=0, right shift only when low bits are zero.
generate
    if (NEED_RIGHT_SHIFT == 1) begin : GEN_RIGHT_SHIFT
        assign lsb_aligned_o                     = (denorm_shift_neg == 1'b1) ?
                                                   (((sig_norm >> (-denorm_shift_cnt)) <<
                                                     (-denorm_shift_cnt)) == sig_norm) :
                                                   1'b1;
        assign man_dst_denorm                    = (denorm_shift_neg == 1'b1) ?
                                                   (sig_norm_ext >> (-denorm_shift_cnt)) :
                                                   (sig_norm_ext << denorm_shift_cnt);
    end
    else begin : NO_RIGHT_SHIFT
        assign lsb_aligned_o                     = 1'b1;
        assign man_dst_denorm                    = (sig_norm_ext << denorm_shift_cnt);
    end
endgenerate

// ---- Result packing ----
assign result_normal                         = {sign,
                                               exp_final[DST_EXP_WIDTH-1:0],
                                               man_dst_norm};
assign result_denorm                         = {sign,
                                               {DST_EXP_WIDTH{1'b0}},
                                               man_dst_denorm};
always @(*)
begin : DATA_PROC
    //VCS coverage off
    data_lane = result_normal;
    //VCS coverage on
    //VCS coverage off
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
    else if (to_denorm == 1'b1)
        data_lane = result_denorm;
    else
    begin
        // (fallthrough: result_normal already assigned as default)
    end
    //VCS coverage on
end

always @(*)
begin : STATUS_PROC
    //VCS coverage off
    status_int[7] = 1'b0;
    status_int[6] = 1'b0;
    status_int[5] = 1'b0;
    status_int[4] = 1'b0;
    status_int[3] = 1'b0;
    status_int[2] = 1'b0;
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
    // status[1] (denormal_in) must not be set when input is +0/-0 (is_zero has priority).
    status_int[1] = (is_denorm | to_denorm) & ~is_zero;
    //VCS coverage on
end

assign z_o                                         = data_lane;
assign status_o                                    = status_int;

endmodule
`endif // CBB_SIMD_FP_UNPACK_LANE_V
// =====================================================================================================================
// End
// =====================================================================================================================
