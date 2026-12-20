// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/09/02
// Description  : Multi-format floating-point SIMD scaling shifter (pure combinational)
//                z = a * 2^sh per lane (exponent add/sub, not bit-level shift)
//                Format fixed at synthesis by SIG_WIDTH/EXP_WIDTH (one format per instance):
//                  FP64(52,11) FP32(23,8) FP16(10,5) BF16(7,8) FP8_E4M3(3,4)
//                  FP8_E5M2(2,5) FP4_E2M1(1,2), other width pairs = custom IEEE-style format
//                Special-value semantics auto-derived from width pair:
//                  (3,4)=E4M3: no Inf, NaN=S.1111.111, overflow -> NaN (OCP OFP8)
//                  (1,2)=E2M1: no Inf/NaN, overflow saturates to +/-6.0 (OCP MXFP4)
//                NUM_LANE independent lanes, total width = NUM_LANE*(SIG_WIDTH+EXP_WIDTH+1)
//                sh: per-lane signed shift amount (2's complement, positive scales up)
//                rnd: 00=RNE 01=RZ 10=RDN 11=RUP (always active, same encoding as RISC-V frm)
//                status: 4 flags per lane {NX,UF,OF,NV} (all-zero when STATUS_EN=0)
// =====================================================================================================================
`ifndef CBB_SIMD_FP_SHIFT_V
`define CBB_SIMD_FP_SHIFT_V
module CBB_SIMD_FP_SHIFT
  #(
   parameter NUM_LANE                                      = 2,                // SIMD lane count
   parameter SIG_WIDTH                                     = 23,               // Fraction width (1~253)
   parameter EXP_WIDTH                                     = 8,                // Exponent width (2~31)
   parameter SH_W                                          = 8,                // Per-lane shift-amount width (4~12, 2's complement)
   parameter STATUS_EN                                     = 0,                // 1 = enable status flag output
   parameter FTZ_EN                                        = 0                 // 1 = flush denormals to zero (FTZ/DAZ)
   )
   (
   input           [NUM_LANE*(SIG_WIDTH+EXP_WIDTH+1)-1:0]  a,                  // FP data input (NUM_LANE lanes)
   input           [NUM_LANE*SH_W-1:0]                     sh,                 // Per-lane shift amount (signed, 2's complement)
   input           [1:0]                                   rnd,                // Rounding mode: 00=RNE 01=RZ 10=RDN 11=RUP
   output          [NUM_LANE*(SIG_WIDTH+EXP_WIDTH+1)-1:0]  z,                  // Result a * 2^sh (same lane layout as input)
   output          [NUM_LANE*4-1:0]                        status              // Per-lane flags {NX,UF,OF,NV}, lane i at [4i+3:4i]
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------
localparam LANE_W                                          = SIG_WIDTH + EXP_WIDTH + 1;  // Lane width
localparam IS_E4M3                                         = (SIG_WIDTH == 3) && (EXP_WIDTH == 4);
                                                                                         // FP8 E4M3: no Inf, NaN = S.1111.111
localparam IS_E2M1                                         = (SIG_WIDTH == 1) && (EXP_WIDTH == 2);
                                                                                         // FP4 E2M1: no Inf/NaN, saturate to +/-6.0
localparam HAS_INF                                         = ((IS_E4M3 == 1) || (IS_E2M1 == 1)) ? 0 : 1;
localparam HAS_NAN                                         = (IS_E4M3 == 1) ? 1 : 0;     // NaN-only special encoding (E4M3)
localparam EW                                              = EXP_WIDTH;                  // Exponent width
localparam FW                                              = SIG_WIDTH;                  // Fraction width
localparam W                                               = FW + 4;                     // Significand working width: hidden + frac + G,R,S
localparam XW                                              = 16;                         // Internal signed exponent math width
localparam [EW-1:0] EINF                                   = {EW{1'b1}};                 // Exponent field: all ones
localparam [EW-1:0] EMAX                                   = (HAS_INF == 1) ? (EINF - {{(EW-1){1'b0}}, 1'b1}) : EINF;
                                                                                         // Max normal exponent field
localparam [EW-1:0] EXP_ONE                                = {{(EW-1){1'b0}}, 1'b1};     // Exponent field value 1 (Emin)
localparam W_MINUS_1                                       = W - 1;                      // W-1 (max leading-zero count)
localparam [8:0] W_DEC                                     = W_MINUS_1[0+:9];            // W-1 in 9 bits (LZC)
localparam RSH_LIM_INT                                     = FW + 2;                     // Denormal shift limit (result < 1/4 ulp beyond)
localparam [8:0] RSH_LIM_9                                 = RSH_LIM_INT[0+:9];          // FW+2 in 9 bits
localparam signed [XW-1:0] RSH_LIM                         = {{(XW-9){1'b0}}, RSH_LIM_9};// FW+2 in signed XW bits (rsh compare)
localparam [FW-1:0] NAN_FRAC                               = (HAS_INF == 1) ? {1'b1, {(FW-1){1'b0}}} : {FW{1'b1}};

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals Declarations (per-lane arrays, index = lane number)
// ---------------------------------------------------------------------------------------------------------------------
// lane slice
wire               [LANE_W-1:0]                  a_lane      [0:NUM_LANE-1];
wire               [SH_W-1:0]                    sh_lane     [0:NUM_LANE-1];
// unpack / classify
wire                                             sa          [0:NUM_LANE-1];
wire               [EW-1:0]                      ea          [0:NUM_LANE-1];
wire               [FW-1:0]                      fa          [0:NUM_LANE-1];
wire                                             zero_a      [0:NUM_LANE-1];
wire                                             den_a       [0:NUM_LANE-1];
wire                                             inf_a       [0:NUM_LANE-1];
wire                                             nan_a       [0:NUM_LANE-1];
wire                                             snan_a      [0:NUM_LANE-1];
wire                                             ftz_a       [0:NUM_LANE-1];
wire               [EW-1:0]                      ea_eff      [0:NUM_LANE-1];
wire               [W-1:0]                       sig_a       [0:NUM_LANE-1];
// special value bypass
wire                                             special_vld [0:NUM_LANE-1];
wire                                             nv_special  [0:NUM_LANE-1];
wire               [LANE_W-1:0]                  res_special [0:NUM_LANE-1];
wire                                             zero_bypass [0:NUM_LANE-1];
// normalization (leading-zero count + left shift)
reg                [8:0]                         zc          [0:NUM_LANE-1];
wire               [W-1:0]                       norm_sig    [0:NUM_LANE-1];
wire signed        [XW-1:0]                      exp_norm    [0:NUM_LANE-1];
// exponent scale
wire signed        [XW-1:0]                      sh_ext      [0:NUM_LANE-1];
wire signed        [XW-1:0]                      exp_s       [0:NUM_LANE-1];
wire                                             res_sign    [0:NUM_LANE-1];
// underflow denormalize
wire                                             tiny        [0:NUM_LANE-1];
wire signed        [XW-1:0]                      rsh         [0:NUM_LANE-1];
wire                                             den_over    [0:NUM_LANE-1];
wire                                             sticky_uf   [0:NUM_LANE-1];
wire               [W-1:0]                       norm_sig_uf [0:NUM_LANE-1];
wire signed        [XW-1:0]                      exp_uf      [0:NUM_LANE-1];
// rounding
wire                                             g_bit       [0:NUM_LANE-1];
wire                                             r_bit       [0:NUM_LANE-1];
wire                                             s_bit       [0:NUM_LANE-1];
wire                                             inexact     [0:NUM_LANE-1];
reg                                              round_up    [0:NUM_LANE-1];
wire               [FW+1:0]                      mant_r      [0:NUM_LANE-1];
wire                                             den_bump    [0:NUM_LANE-1];
wire signed        [XW-1:0]                      exp_out     [0:NUM_LANE-1];
// overflow / pack
wire                                             ovf         [0:NUM_LANE-1];
wire                                             ftz_min     [0:NUM_LANE-1];
reg                [LANE_W-1:0]                  z_lane      [0:NUM_LANE-1];
reg                [3:0]                         st_lane     [0:NUM_LANE-1];

// ---------------------------------------------------------------------------------------------------------------------
// SIMD Lane Array: NUM_LANE identical lanes, fully independent
// ---------------------------------------------------------------------------------------------------------------------
genvar gl;
generate
  for (gl = 0; gl < NUM_LANE; gl = gl + 1)
  begin : LANE_LOOP

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 1: lane slice, unpack, classify
    // -----------------------------------------------------------------------------------------------------------------
    assign a_lane[gl]        = a[gl*LANE_W +: LANE_W];
    assign sh_lane[gl]       = sh[gl*SH_W +: SH_W];

    assign sa[gl]            = a_lane[gl][LANE_W-1];
    assign ea[gl]            = a_lane[gl][LANE_W-2:FW];
    assign fa[gl]            = a_lane[gl][FW-1:0];

    assign den_a[gl]         = (ea[gl] == {EW{1'b0}}) && (fa[gl] != {FW{1'b0}});
    assign zero_a[gl]        = (ea[gl] == {EW{1'b0}}) && (fa[gl] == {FW{1'b0}});
    assign inf_a[gl]         = (HAS_INF == 1) && (ea[gl] == EINF) && (fa[gl] == {FW{1'b0}});
    assign nan_a[gl]         = (HAS_INF == 1) ? ((ea[gl] == EINF) && (fa[gl] != {FW{1'b0}}))
                             : ((HAS_NAN == 1) && (ea[gl] == EINF) && (fa[gl] == {FW{1'b1}}));
                                                                               // E4M3: NaN = S.1111.111 only; FP4: none
    assign snan_a[gl]        = (HAS_INF == 1) && nan_a[gl] && (fa[gl][FW-1] == 1'b0);
    assign ftz_a[gl]         = (FTZ_EN == 1) && den_a[gl];

    // Effective exponent / significand (denormal: hidden=0, exponent field treated as Emin=1)
    assign ea_eff[gl]        = (ea[gl] == {EW{1'b0}}) ? EXP_ONE : ea[gl];
    assign sig_a[gl]         = {(ea[gl] != {EW{1'b0}}), fa[gl], 3'b000};

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 2: special value bypass (NaN / Inf / Zero)
    // -----------------------------------------------------------------------------------------------------------------
    assign special_vld[gl]   = nan_a[gl] || inf_a[gl];
    assign nv_special[gl]    = snan_a[gl];
    assign res_special[gl]   = (nan_a[gl] == 1'b1) ? {1'b0, EINF, NAN_FRAC}
                               : {sa[gl], EINF, {FW{1'b0}}};
                                                                               // Inf preserved by scaling (sign kept)
    assign zero_bypass[gl]   = zero_a[gl] || ftz_a[gl];                        // Zero (or FTZ-flushed denormal) stays zero

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 3: normalization (leading-zero count + left shift; normal input yields zc=0)
    // -----------------------------------------------------------------------------------------------------------------
    always @*
    begin : LZC_PROC
      integer li;
      zc[gl]                 = 9'd0;
      for (li = 0; li < W; li = li + 1)
      begin
        if (sig_a[gl][li] == 1'b1)
          zc[gl]  = W_DEC - li[8:0];                                           // Last hit wins = MSB position
      end
    end
    assign norm_sig[gl]      = sig_a[gl] << zc[gl];
    assign exp_norm[gl]      = $signed({{(XW-EW){1'b0}}, ea_eff[gl]}) - $signed({{(XW-9){1'b0}}, zc[gl]});

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 4: exponent scale (effective biased exponent + signed shift amount)
    // -----------------------------------------------------------------------------------------------------------------
    assign sh_ext[gl]        = {{(XW-SH_W){sh_lane[gl][SH_W-1]}}, sh_lane[gl]};
    assign exp_s[gl]         = exp_norm[gl] + sh_ext[gl];
    assign res_sign[gl]      = sa[gl];                                         // Scaling preserves sign

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 5: underflow denormalize (right shift until exponent = Emin; skipped when FTZ)
    // rsh >= FW+2 (den_over): result is below 1/4 ulp, significand collapses to sticky-only
    // -----------------------------------------------------------------------------------------------------------------
    assign tiny[gl]          = (exp_s[gl][XW-1] == 1'b1) || (exp_s[gl] == $signed({XW{1'b0}}));
                                                                               // Signed exp_s < 1 (negative or zero)
    assign rsh[gl]           = $signed({{(XW-1){1'b0}}, 1'b1}) - exp_s[gl];    // >= 1 when tiny
    assign den_over[gl]      = (rsh[gl] >= RSH_LIM);
    assign sticky_uf[gl]     = (den_over[gl] == 1'b1) ? 1'b1 : |(norm_sig[gl] << (W - rsh[gl]));
    assign norm_sig_uf[gl]   = ((tiny[gl] == 1'b1) && (FTZ_EN == 0)) ?
                                 ((den_over[gl] == 1'b1) ? {{(W-1){1'b0}}, 1'b1}
                                                         : ((norm_sig[gl] >> rsh[gl]) | {{(W-1){1'b0}}, sticky_uf[gl]}))
                             : norm_sig[gl];
    assign exp_uf[gl]        = ((tiny[gl] == 1'b1) && (FTZ_EN == 0)) ? {XW{1'b0}} : exp_s[gl];

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 6: rounding (G/R/S at norm_sig_uf[2:0], fraction LSB at norm_sig_uf[3])
    // -----------------------------------------------------------------------------------------------------------------
    assign g_bit[gl]         = norm_sig_uf[gl][2];
    assign r_bit[gl]         = norm_sig_uf[gl][1];
    assign s_bit[gl]         = norm_sig_uf[gl][0];
    assign inexact[gl]       = g_bit[gl] | r_bit[gl] | s_bit[gl];
    always @(*)
    begin : ROUND_PROC
      case (rnd)
        2'b00:   round_up[gl]= (g_bit[gl] == 1'b1)
                             && ((r_bit[gl] == 1'b1) || (s_bit[gl] == 1'b1) || (norm_sig_uf[gl][3] == 1'b1));
        2'b01:   round_up[gl]= 1'b0;
        2'b10:   round_up[gl]= (res_sign[gl] == 1'b1) && (inexact[gl] == 1'b1);
        2'b11:   round_up[gl]= (res_sign[gl] == 1'b0) && (inexact[gl] == 1'b1);
        default: round_up[gl]= 1'b0;
      endcase
    end
    // Rounding carry out of the significand (bit FW+1) is provably impossible for
    // scaling: the normal path has GRS=0 (round_up=0); the denormalized path has
    // hidden bit 0, so the max sum is 2^FW (handled by den_bump, not a carry).
    assign mant_r[gl]        = {1'b0, norm_sig_uf[gl][W-1:3]} + {{(FW+1){1'b0}}, round_up[gl]};
    assign den_bump[gl]      = (exp_uf[gl] == $signed({XW{1'b0}})) && (mant_r[gl][FW] == 1'b1);
                                                                               // Denormal rounded up to MinNorm
    assign exp_out[gl]       = exp_uf[gl] + $signed({{(XW-1){1'b0}}, den_bump[gl]});

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 7: overflow detection
    // -----------------------------------------------------------------------------------------------------------------
    assign ovf[gl]           = (exp_out[gl] > $signed({{(XW-EW){1'b0}}, EMAX}))
                             || ((HAS_INF == 0) && (HAS_NAN == 1)
                                 && (exp_out[gl] == $signed({{(XW-EW){1'b0}}, EINF})) && (mant_r[gl][FW-1:0] == {FW{1'b1}}));
                                                                               // E4M3: rounding into NaN pattern is overflow
    assign ftz_min[gl]       = ((rnd == 2'b11) && (res_sign[gl] == 1'b0))
                             || ((rnd == 2'b10) && (res_sign[gl] == 1'b1));    // Underflow/overflow table: MinNorm / Inf cases

    // -----------------------------------------------------------------------------------------------------------------
    // Stage 8: result pack (bypass / zero / FTZ flush / overflow / denormal / normal)
    // -----------------------------------------------------------------------------------------------------------------
    always @*
    begin : PACK_PROC
      z_lane[gl]        = {res_sign[gl], exp_out[gl][EW-1:0], mant_r[gl][FW-1:0]};  // Normal result
      st_lane[gl]       = {inexact[gl], 3'b000};
      if (special_vld[gl] == 1'b1)
      begin
        z_lane[gl]      = res_special[gl];
        st_lane[gl]     = {3'b000, nv_special[gl]};
      end
      else if (zero_bypass[gl] == 1'b1)
      begin
        z_lane[gl]      = {sa[gl], {(LANE_W-1){1'b0}}};                             // +/-0 (sign kept)
        st_lane[gl]     = 4'b0000;
      end
      else if ((FTZ_EN == 1) && (tiny[gl] == 1'b1))
      begin
        st_lane[gl]     = 4'b1100;                                                  // UF + NX (flushed output differs from exact result)
        if (ftz_min[gl] == 1'b1)
          z_lane[gl]    = {res_sign[gl], EXP_ONE, {FW{1'b0}}};                      // +/-MinNorm (per underflow table)
        else
          z_lane[gl]    = {res_sign[gl], {(LANE_W-1){1'b0}}};                       // +/-0
      end
      else if (ovf[gl] == 1'b1)
      begin
        st_lane[gl]     = 4'b1010;                                                  // OF + NX
        if (HAS_INF == 1)
        begin
          if ((rnd == 2'b00) || (ftz_min[gl] == 1'b1))
            z_lane[gl]  = {res_sign[gl], EINF, {FW{1'b0}}};                         // +/-Inf (per overflow table)
          else
            z_lane[gl]  = {res_sign[gl], EMAX, {FW{1'b1}}};                         // +/-MaxNorm
        end
        else if (HAS_NAN == 1)
          z_lane[gl]    = {1'b0, EINF, {FW{1'b1}}};                                 // E4M3: overflow -> NaN (OCP)
        else
          z_lane[gl]    = {res_sign[gl], EINF, {FW{1'b1}}};                         // FP4: saturate to +/-6.0 (OCP)
      end
      else if (exp_out[gl] == $signed({XW{1'b0}}))
      begin
        z_lane[gl]      = {res_sign[gl], {EW{1'b0}}, mant_r[gl][FW-1:0]};           // Denormal result
        st_lane[gl]     = {inexact[gl], 1'b1, 2'b00};                               // UF (tiny, non-exact-zero) + NX if inexact
      end
    end

    // -----------------------------------------------------------------------------------------------------------------
    // Lane output drive
    // -----------------------------------------------------------------------------------------------------------------
    assign z[gl*LANE_W +: LANE_W] = z_lane[gl];
    assign status[gl*4 +: 4]      = (STATUS_EN == 1) ? st_lane[gl] : 4'b0000;

  end
endgenerate

endmodule
`endif
// =====================================================================================================================
// Modified history
// =====================================================================================================================
// 2026/09/02  v1.0  Initial release: per-lane FP scaling (z = a * 2^sh), format by
//                   SIG_WIDTH/EXP_WIDTH parameter, sibling of CBB_SIMD_FP_ADDSUB
// 2026/09/02  v1.1  Lint cleanup: RSH_LIM width-safe signed localparam (W164a);
//                   $signed cast on ea_eff in exp_norm (SignedUnsignedExpr-ML)
// 2026/09/02  v1.2  Removed provably-unreachable logic (coverage): mant_c rounding
//                   carry renormalize (normal path has GRS=0 -> round_up=0; denormal
//                   path has hidden=0 -> max sum 2^FW, covered by den_bump)
//
