// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-08
// Description  : Synthesis wrapper for CBB_SIMD_INT_VAR_SHIFT. Registers inputs/outputs (2-cycle latency) for
//                1 GHz timing closure. Core runtime shift_mode / shift_amt are passed through the pipeline.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_VAR_SHIFT_WRAPPER_V
`define CBB_SIMD_INT_VAR_SHIFT_WRAPPER_V

module CBB_SIMD_INT_VAR_SHIFT_WRAPPER
  #(
   parameter LANE_NUM                            = 4,                          // Number of parallel SIMD data lanes
   parameter DATA_WIDTH                          = 16,                         // Data bit width per SIMD lane
   parameter AMT_WIDTH                           = 4                           // Shift amount bit width per lane
   )
   (
   input  wire                                   clk,
   input  wire                                   rst_n,
   input  wire     [1:0]                         shift_mode,                   // Runtime shift mode control
   input  wire     [LANE_NUM*DATA_WIDTH-1:0]     din,                          // Input packed SIMD data vector bus
   input  wire     [LANE_NUM*AMT_WIDTH-1:0]      shift_amt,                    // Input packed shift amount bus
   output reg      [LANE_NUM*DATA_WIDTH-1:0]     dout                          // Output packed SIMD data vector bus
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
reg      [LANE_NUM*DATA_WIDTH-1:0]               din_reg;
reg      [LANE_NUM*AMT_WIDTH-1:0]                shift_amt_reg;
reg      [1:0]                                   shift_mode_reg;
wire     [LANE_NUM*DATA_WIDTH-1:0]               dout_comb;

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    din_reg        <= {(LANE_NUM*DATA_WIDTH){1'b0}};
    shift_amt_reg  <= {(LANE_NUM*AMT_WIDTH){1'b0}};
    shift_mode_reg <= 2'd0;
  end else begin
    din_reg        <= din;
    shift_amt_reg  <= shift_amt;
    shift_mode_reg <= shift_mode;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// DUT Instantiation
// ---------------------------------------------------------------------------------------------------------------------
CBB_SIMD_INT_VAR_SHIFT
  #(
   .LANE_NUM   (LANE_NUM),
   .DATA_WIDTH (DATA_WIDTH),
   .AMT_WIDTH  (AMT_WIDTH)
   )
  U_CBB_SIMD_INT_VAR_SHIFT
   (
   .shift_mode (shift_mode_reg),
   .din        (din_reg),
   .shift_amt  (shift_amt_reg),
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
// 2026-09-15 : CBB Team - Adapted to core runtime `shift_mode` port and SHIFT_AMT_BUS_WIDTH parameterization
//              (AMT_WIDTH now derived inside the core); mode register pipelined with din/shift_amt.
