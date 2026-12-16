// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Saturating absolute value of signed SIMD lanes or pass-through of unsigned lanes.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ABS_V
`define CBB_SIMD_INT_ABS_V


module CBB_SIMD_INT_ABS
   #(
    parameter CBB_SIMD_INT_ABS_DATA_WIDTH       = 8,                    // Signed data width of each SIMD lane
    parameter CBB_SIMD_INT_ABS_LANES            = 8,                    // Number of independent SIMD lanes
    parameter CBB_SIMD_INT_ABS_OUTPUT_MODE      = 0                     // 0: combinational, 1: registered
    )
    (
    input                                        clk_i,                  // Rising-edge clock; unused in mode 0
    input                                        rst_n,                  // Active-low output reset in both modes
    input                                        tc_i,                   // 0: unsigned passthrough, 1: signed ABS
    input          [CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH-1:0]
                                                 din_i,                  // Packed SIMD input lanes
    output wire   [CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH-1:0]
                                                 abs_o                   // Packed unsigned absolute-value lanes
    );

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signal Declarations
// ---------------------------------------------------------------------------------------------------------------------
wire             [CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH-1:0]
                                                 abs_comb;
genvar                                           lane_idx;

// ---------------------------------------------------------------------------------------------------------------------
// Per-Lane Absolute-Value Logic
// ---------------------------------------------------------------------------------------------------------------------
generate
    for (lane_idx = 0; lane_idx < CBB_SIMD_INT_ABS_LANES; lane_idx = lane_idx + 1)
    begin : ABS_LANE_LOOP
        CBB_INT_ABS_SINGLE_LANE
           #(
            .CBB_INT_ABS_DATA_WIDTH              (CBB_SIMD_INT_ABS_DATA_WIDTH)
            )
        U_CBB_INT_ABS_SINGLE_LANE
            (
            .tc_i                                (tc_i),
            .din_i                               (din_i[lane_idx*CBB_SIMD_INT_ABS_DATA_WIDTH +:
                                                        CBB_SIMD_INT_ABS_DATA_WIDTH]),
            .abs_o                               (abs_comb[lane_idx*CBB_SIMD_INT_ABS_DATA_WIDTH +:
                                                           CBB_SIMD_INT_ABS_DATA_WIDTH])
            );
    end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Selectable Output Stage
// ---------------------------------------------------------------------------------------------------------------------
generate
    if (CBB_SIMD_INT_ABS_OUTPUT_MODE == 0)
    begin : COMB_OUTPUT_BRANCH
        assign abs_o                             = (rst_n == 1'b0)
                                                 ? {CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH{1'b0}}
                                                 : abs_comb;
    end
    else
    begin : REGISTERED_OUTPUT_BRANCH
        reg          [CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH-1:0]
                                                 abs_d1;

        always @(posedge clk_i or negedge rst_n)
        begin : OUTPUT_REG_PROC
            if (rst_n == 1'b0)
            begin
                abs_d1                           <= {CBB_SIMD_INT_ABS_LANES*CBB_SIMD_INT_ABS_DATA_WIDTH{1'b0}};
            end
            else
            begin
                abs_d1                           <= abs_comb;
            end
        end

        assign abs_o                             = abs_d1;
    end
endgenerate

endmodule
`endif

// ====================================================================================================================
// Modification History
// Version      Date          Designer            Description
// v2.3         2026/09/15    CBB Team       Added signed/unsigned control and minimum-negative saturation.
// v2.2         2026/09/04    CBB Team       Instantiated one CBB_INT_ABS_SINGLE_LANE module per SIMD lane.
// v2.1         2026/09/04    CBB Team       Added active-low output reset to combinational mode.
// v2.0         2026/09/03    CBB Team       Regenerated for the CBB Verilog RTL Coding Standard v2.0.
// ====================================================================================================================
// End
// ====================================================================================================================
