// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-08
// Description  : Synthesis wrapper for CBB_SIMD_INT_SHIFT. Registers inputs/outputs (2-cycle latency) for
//                1 GHz timing closure. Core shift_mode is a runtime input passed through the pipeline.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_SHIFT_WRAPPER_V
`define CBB_SIMD_INT_SHIFT_WRAPPER_V

module CBB_SIMD_INT_SHIFT_WRAPPER
  #(
   parameter LANE_NUM                            = 4,                          // Number of parallel SIMD data lanes
   parameter DATA_WIDTH                          = 16,                         // Data bit width per SIMD lane
   parameter SHIFT_VAL                           = 2                           // Constant shift distance per lane
   )
   (
   input  wire                                   clk,
   input  wire                                   rst_n,
   input  wire     [1:0]                         shift_mode,                   // Runtime shift mode control
   input  wire     [LANE_NUM*DATA_WIDTH-1:0]     din,                          // Input packed SIMD data vector bus
   output reg      [LANE_NUM*DATA_WIDTH-1:0]     dout                          // Output packed SIMD data vector bus
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
reg      [LANE_NUM*DATA_WIDTH-1:0]               din_reg;
reg      [1:0]                                   shift_mode_reg;
wire     [LANE_NUM*DATA_WIDTH-1:0]               dout_comb;

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    din_reg       <= {(LANE_NUM*DATA_WIDTH){1'b0}};
    shift_mode_reg <= 2'd0;
  end else begin
    din_reg       <= din;
    shift_mode_reg <= shift_mode;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
CBB_SIMD_INT_SHIFT
  #(
   .LANE_NUM   (LANE_NUM),
   .DATA_WIDTH (DATA_WIDTH),
   .SHIFT_VAL  (SHIFT_VAL)
   )
  U_CBB_SIMD_INT_SHIFT
   (
   .shift_mode (shift_mode_reg),
   .din        (din_reg),
   .dout       (dout_comb)
   );

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    dout <= {(LANE_NUM*DATA_WIDTH){1'b0}};
  end else begin
    dout <= dout_comb;
  end
end

endmodule
`endif
// =====================================================================================================================
// Modified history
// =====================================================================================================================
// 2026-09-15 : CBB Team - Adapted to core runtime `shift_mode` port (registered pass-through, pipelined with din).
