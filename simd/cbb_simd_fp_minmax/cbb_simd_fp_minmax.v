// =====================================================================================================================
// (c) Copyright 2026. All rights reserved.
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-09
// Description  : Parameterized combinational SIMD floating-point MIN/MAX datapath.
// Assumptions  : FP_FORMAT is static and LANE_NUM is a positive integer.
// =====================================================================================================================

`ifndef CBB_SIMD_FP_MINMAX_V
`define CBB_SIMD_FP_MINMAX_V

module CBB_SIMD_FP_MINMAX
  #(
   parameter integer LANE_NUM                       = 4,                      // Number of SIMD lanes
   parameter integer FP_FORMAT                      = 1                       // 0..6: FP64/FP32/FP16/BF16/FP8E4M3/FP8E5M2/FP4E2M1
   )
   (
   input  wire     [(LANE_NUM*((FP_FORMAT == 0) ? 64 :
                    ((FP_FORMAT == 1) ? 32 :
                    ((FP_FORMAT == 2) ? 16 :
                    ((FP_FORMAT == 3) ? 16 :
                    ((FP_FORMAT == 4) ? 8 :
                    ((FP_FORMAT == 5) ? 8 : 4)))))))-1:0] a,                    // SIMD input vector A
   input  wire     [(LANE_NUM*((FP_FORMAT == 0) ? 64 :
                    ((FP_FORMAT == 1) ? 32 :
                    ((FP_FORMAT == 2) ? 16 :
                    ((FP_FORMAT == 3) ? 16 :
                    ((FP_FORMAT == 4) ? 8 :
                    ((FP_FORMAT == 5) ? 8 : 4)))))))-1:0] b,                    // SIMD input vector B
   input  wire                                             op,                   // 0 selects MIN, 1 selects MAX
   input  wire                                             nan_mode,             // 0 ignores single NaN, 1 propagates NaN
   output wire     [(LANE_NUM*((FP_FORMAT == 0) ? 64 :
                    ((FP_FORMAT == 1) ? 32 :
                    ((FP_FORMAT == 2) ? 16 :
                    ((FP_FORMAT == 3) ? 16 :
                    ((FP_FORMAT == 4) ? 8 :
                    ((FP_FORMAT == 5) ? 8 : 4)))))))-1:0] y                     // SIMD output vector
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam integer FP64                            = 0;
localparam integer FP32                            = 1;
localparam integer FP16                            = 2;
localparam integer BF16                            = 3;
localparam integer FP8_E4M3                        = 4;
localparam integer FP8_E5M2                        = 5;
localparam integer FP4_E2M1                        = 6;
localparam integer FP_WIDTH                        = (FP_FORMAT == FP64) ? 64 :
                                                     ((FP_FORMAT == FP32) ? 32 :
                                                     (((FP_FORMAT == FP16) || (FP_FORMAT == BF16)) ? 16 :
                                                     (((FP_FORMAT == FP8_E4M3) || (FP_FORMAT == FP8_E5M2)) ? 8 : 4)));
localparam integer EXP_WIDTH                       = (FP_FORMAT == FP64) ? 11 :
                                                     ((FP_FORMAT == FP32) ? 8 :
                                                     ((FP_FORMAT == FP16) ? 5 :
                                                     ((FP_FORMAT == BF16) ? 8 :
                                                     ((FP_FORMAT == FP8_E4M3) ? 4 :
                                                     ((FP_FORMAT == FP8_E5M2) ? 5 : 2)))));
localparam integer FRAC_WIDTH                      = FP_WIDTH - 1 - EXP_WIDTH;
localparam integer DATA_WIDTH                      = LANE_NUM * FP_WIDTH;
localparam integer CONFIG_VALID                    = ((LANE_NUM >= 1) &&
                                                     (FP_FORMAT >= FP64) &&
                                                     (FP_FORMAT <= FP4_E2M1));

// ---------------------------------------------------------------------------------------------------------------------
// Elaboration-Time Parameter Check
// ---------------------------------------------------------------------------------------------------------------------
generate
  if (CONFIG_VALID == 0)
  begin : INVALID_CONFIG_BRANCH
    CBB_INVALID_CONFIG
    U_CBB_INVALID_CONFIG
    (
    );
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// NaN Quieting Function
// ---------------------------------------------------------------------------------------------------------------------
function [FP_WIDTH-1:0] QUIET_NAN;
  input [FP_WIDTH-1:0] value;
  begin
    QUIET_NAN = value;
    QUIET_NAN[FRAC_WIDTH-1] = 1'b1;
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Independent Per-Lane Floating-Point Compare And Select
// ---------------------------------------------------------------------------------------------------------------------
genvar lane_idx;
generate
  for (lane_idx = 0; lane_idx < LANE_NUM; lane_idx = lane_idx + 1)
  begin : LANE_LOOP
    wire             [FP_WIDTH-1:0]                a_lane;
    wire             [FP_WIDTH-1:0]                b_lane;
    wire                                             a_sign;
    wire                                             b_sign;
    wire             [EXP_WIDTH-1:0]                a_exp;
    wire             [EXP_WIDTH-1:0]                b_exp;
    wire             [FRAC_WIDTH-1:0]               a_frac;
    wire             [FRAC_WIDTH-1:0]               b_frac;
    wire             [EXP_WIDTH+FRAC_WIDTH-1:0]     a_mag;
    wire             [EXP_WIDTH+FRAC_WIDTH-1:0]     b_mag;
    wire                                             a_is_zero;
    wire                                             b_is_zero;
    wire                                             a_is_nan;
    wire                                             b_is_nan;
    wire                                             both_nan;
    wire                                             sign_diff;
    wire                                             mag_less;
    wire                                             mag_greater;
    wire                                             a_less;
    wire                                             a_greater;
    reg              [FP_WIDTH-1:0]                selected_lane;

    assign a_lane       = a[lane_idx*FP_WIDTH +: FP_WIDTH];
    assign b_lane       = b[lane_idx*FP_WIDTH +: FP_WIDTH];
    assign y[lane_idx*FP_WIDTH +: FP_WIDTH] = selected_lane;
    assign a_sign       = a_lane[FP_WIDTH-1];
    assign b_sign       = b_lane[FP_WIDTH-1];
    assign a_exp        = a_lane[FRAC_WIDTH +: EXP_WIDTH];
    assign b_exp        = b_lane[FRAC_WIDTH +: EXP_WIDTH];
    assign a_frac       = a_lane[FRAC_WIDTH-1:0];
    assign b_frac       = b_lane[FRAC_WIDTH-1:0];
    assign a_mag        = {a_exp, a_frac};
    assign b_mag        = {b_exp, b_frac};
    assign a_is_zero    = (a_exp == {EXP_WIDTH{1'b0}}) &&
                          (a_frac == {FRAC_WIDTH{1'b0}});
    assign b_is_zero    = (b_exp == {EXP_WIDTH{1'b0}}) &&
                          (b_frac == {FRAC_WIDTH{1'b0}});
    if (FP_FORMAT == FP4_E2M1)
      begin : FP4_SPECIAL_BRANCH
        assign a_is_nan = 1'b0;
        assign b_is_nan = 1'b0;
      end
      else if (FP_FORMAT == FP8_E4M3)
      begin : E4M3_SPECIAL_BRANCH
        assign a_is_nan = (&a_exp) && (&a_frac);
        assign b_is_nan = (&b_exp) && (&b_frac);
      end
      else
      begin : IEEE_SPECIAL_BRANCH
        assign a_is_nan = (&a_exp) && (|a_frac);
        assign b_is_nan = (&b_exp) && (|b_frac);
      end
    assign both_nan     = a_is_nan && b_is_nan;
    assign sign_diff    = a_sign ^ b_sign;
    assign mag_less     = (a_mag < b_mag);
    assign mag_greater  = (a_mag > b_mag);
    assign a_less       = (sign_diff == 1'b1) ?
                          a_sign :
                          ((a_sign == 1'b1) ? mag_greater : mag_less);
    assign a_greater    = (sign_diff == 1'b1) ?
                          b_sign :
                          ((a_sign == 1'b1) ? mag_less : mag_greater);

    always @(*)
    begin : SELECT_PROC
      selected_lane = b_lane;

      if (both_nan == 1'b1)
      begin
        selected_lane = QUIET_NAN(a_lane);
      end
      else if (a_is_nan == 1'b1)
      begin
        if (nan_mode == 1'b1)
        begin
          selected_lane = QUIET_NAN(a_lane);
        end
      end
      else if (b_is_nan == 1'b1)
      begin
        if (nan_mode == 1'b1)
        begin
          selected_lane = QUIET_NAN(b_lane);
        end
        else
        begin
          selected_lane = a_lane;
        end
      end
      else if ((a_is_zero == 1'b1) && (b_is_zero == 1'b1) &&
               (sign_diff == 1'b1))
      begin
        if (op == 1'b0)
        begin
          selected_lane = (a_sign == 1'b1) ? a_lane : b_lane;
        end
        else
        begin
          selected_lane = (a_sign == 1'b0) ? a_lane : b_lane;
        end
      end
      else if (a_less == 1'b1)
      begin
        selected_lane = (op == 1'b0) ? a_lane : b_lane;
      end
      else if (a_greater == 1'b1)
      begin
        selected_lane = (op == 1'b0) ? b_lane : a_lane;
      end
    end
  end
endgenerate

endmodule
`endif

// =====================================================================================================================
// Modification history:
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-09 | DVicer       | Initial version
// =====================================================================================================================
