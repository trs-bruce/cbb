// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-08-17
// Description  : cbb_simd_fp_pack.v - SIMD floating-point precision down-converter.
//                Latency      : 1 cycle, fixed.
//                Throughput   : 1 lane-vector per cycle (no flow control).
//                Narrows each HI lane to LO (FP32/FP16/BF16/FP8 E4M3/E5M2 matrix) with 5
//                runtime rounding modes + default truncation.  Elaborates one
//                CBB_SIMD_FP_PACK_LANE per lane; lanes are fully decoupled.
// =====================================================================================================================


`ifndef CBB_SIMD_FP_PACK_V
`define CBB_SIMD_FP_PACK_V
module CBB_SIMD_FP_PACK
   #(
    parameter LANE_NUM                              = 4,                          // SIMD lane count (>=1)
    // Format is fixed at elaboration, not selectable by a runtime port.
    parameter SRC_SIG_WIDTH                         = 23,                         // Source mantissa width (FP32)
    parameter SRC_EXP_WIDTH                         = 8,                          // Source exponent width (FP32)
    parameter DST_SIG_WIDTH                         = 7,                          // Target mantissa width (BF16)
    parameter DST_EXP_WIDTH                         = 8                           // Target exponent width (BF16)
    )
    (
    input                                            clk,                          // System clock
    input                                            rst_n,                        // Async reset (active low)
    // Data (no handshake: data_i is sampled every cycle, data_o is valid one cycle later)
    input          [LANE_NUM*(SRC_SIG_WIDTH+SRC_EXP_WIDTH+1)-1:0] data_i,          // LANE_NUM-lane source FP vector
    input          [2:0]                            rnd_i,                        // Rounding mode (5 codes + RZ)
    output reg     [LANE_NUM*(DST_SIG_WIDTH+DST_EXP_WIDTH+1)-1:0] data_o,          // LANE_NUM-lane target FP vector
    output reg     [LANE_NUM*8-1:0]                 status_o                       // Per-lane 8-bit status vector
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------
localparam SRC_TOTAL                                = SRC_SIG_WIDTH + SRC_EXP_WIDTH + 1;
localparam DST_TOTAL                                = DST_SIG_WIDTH + DST_EXP_WIDTH + 1;

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals Declarations
// ---------------------------------------------------------------------------------------------------------------------
wire               [LANE_NUM*DST_TOTAL-1:0]         data_comb;
wire               [LANE_NUM*8-1:0]                 status_comb;

// ---------------------------------------------------------------------------------------------------------------------
// Per-Lane Module Instantiation
// ---------------------------------------------------------------------------------------------------------------------
// Each lane is sliced, converted and written back independently (no inter-lane coupling).
genvar lane_idx;
generate
    for (lane_idx = 0; lane_idx < LANE_NUM; lane_idx = lane_idx + 1)
    begin : PACK_LANE_LOOP
        wire              [SRC_TOTAL-1:0]           data_lane;
        wire              [DST_TOTAL-1:0]           z_lane;
        wire              [7:0]                     status_lane;

        assign data_lane                            = data_i[lane_idx*SRC_TOTAL +: SRC_TOTAL];

        CBB_SIMD_FP_PACK_LANE
          #(
           .SRC_SIG_WIDTH                     (SRC_SIG_WIDTH                          ),
           .SRC_EXP_WIDTH                     (SRC_EXP_WIDTH                          ),
           .DST_SIG_WIDTH                     (DST_SIG_WIDTH                          ),
           .DST_EXP_WIDTH                     (DST_EXP_WIDTH                          )
           )
           U_CBB_SIMD_FP_PACK_LANE
           (
           .data_i                            (data_lane                              ),
           .rnd_i                             (rnd_i                                  ),
           .z_o                               (z_lane                                 ),
           .status_o                          (status_lane                            )
           );

        assign data_comb[lane_idx*DST_TOTAL +: DST_TOTAL] = z_lane;
        assign status_comb[lane_idx*8 +: 8]               = status_lane;
    end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Output Register (fixed 1-cycle latency, one vector per cycle)
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUT_REG_PROC
    if (rst_n == 1'b0)
    begin
        data_o       <= {LANE_NUM*DST_TOTAL{1'b0}};
        status_o     <= {LANE_NUM*8{1'b0}};
    end
    else
    begin
        data_o       <= data_comb;
        status_o     <= status_comb;
    end
end

// ---------------------------------------------------------------------------------------------------------------------
// Parameter Validation (simulation only)
// ---------------------------------------------------------------------------------------------------------------------
// synthesis translate_off
//VCS coverage off
initial
begin : PARAM_CHECK_PROC
    integer valid_cfg;

    valid_cfg = 0;
    if ((SRC_SIG_WIDTH == 23) && (SRC_EXP_WIDTH == 8))
    begin
        if (((DST_SIG_WIDTH == 10) && (DST_EXP_WIDTH == 5)) ||
            ((DST_SIG_WIDTH == 7)  && (DST_EXP_WIDTH == 8)) ||
            ((DST_SIG_WIDTH == 3)  && (DST_EXP_WIDTH == 4)) ||
            ((DST_SIG_WIDTH == 2)  && (DST_EXP_WIDTH == 5)))
            valid_cfg = 1;
    end
    else if ((SRC_SIG_WIDTH == 10) && (SRC_EXP_WIDTH == 5))
    begin
        if (((DST_SIG_WIDTH == 7)  && (DST_EXP_WIDTH == 8)) ||
            ((DST_SIG_WIDTH == 3)  && (DST_EXP_WIDTH == 4)) ||
            ((DST_SIG_WIDTH == 2)  && (DST_EXP_WIDTH == 5)))
            valid_cfg = 1;
    end
    else if ((SRC_SIG_WIDTH == 7) && (SRC_EXP_WIDTH == 8))
    begin
        if (((DST_SIG_WIDTH == 3)  && (DST_EXP_WIDTH == 4)) ||
            ((DST_SIG_WIDTH == 2)  && (DST_EXP_WIDTH == 5)))
            valid_cfg = 1;
    end

    if ((valid_cfg == 0) || (LANE_NUM < 1))
    begin
        $fatal(1, "CBB_SIMD_FP_PACK: invalid config LANE_NUM=%0d SRC(%0d,%0d)->DST(%0d,%0d)",
               LANE_NUM, SRC_SIG_WIDTH, SRC_EXP_WIDTH, DST_SIG_WIDTH, DST_EXP_WIDTH);
    end
end
//VCS coverage on
// synthesis translate_on

endmodule
`endif // CBB_SIMD_FP_PACK_V
// =====================================================================================================================
// End
// =====================================================================================================================
