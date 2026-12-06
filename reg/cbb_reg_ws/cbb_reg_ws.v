// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-07-23
// Description  : Write-1-to-set (W1S) register: software writes 1 to set a bit and 0 to keep it, with higher-priority hardware set for control-bit enable and per-bit flag setting.
// =====================================================================================================================
`ifndef CBB_REG_WS_V
`define CBB_REG_WS_V
module CBB_REG_WS
  #(
   parameter                                     DATA_WIDTH     = 32,                    // Register width (>=1)
   parameter       [DATA_WIDTH-1:0]              DFLT_VALUE     = {DATA_WIDTH{1'b0}}     // Default value
   )
   (
   input                                         clk,                          // Clock, rising edge
   input                                         rst_n,                        // Async reset (active low)
   input                                         hw_set,                       // HW set pulse (active high)
   input           [DATA_WIDTH-1:0]              hw_set_data,                  // HW set data
   input                                         wr_en,                        // Write enable (active high)
   input           [DATA_WIDTH-1:0]              wdata,                        // Write data (1=set, 0=keep)
   output          [DATA_WIDTH-1:0]              rdata                         // Read data (combinational output)
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [DATA_WIDTH-1:0]              reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Main Logic: Register + Write-1-to-Set (W1S, per-bit independent)
//   hw_set=1   -> reg_q <= hw_set_data (HW set priority)
//   else wr_en -> reg_q <= reg_q | wdata (write 1 sets, write 0 keeps)
//   Per-bit: wdata bit handled independently; OR gate sets directly —
//     wdata[i]=1 -> reg_q[i] | 1 = 1 (bit set)
//     wdata[i]=0 -> reg_q[i] | 0 = reg_q[i] (bit kept)
//   No carry/borrow per bit; synthesized as OR gate.
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : REG_WS_PROC
  if (rst_n == 1'b0)
    reg_q               <= DFLT_VALUE;
  else if (hw_set == 1'b1)
    reg_q               <= hw_set_data;
  else if (wr_en == 1'b1)
    reg_q               <= reg_q | wdata;
end

assign rdata            = reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_REG_WS_ASSERT_ON
    `include "cbb_reg_ws_assert.sv"
  `endif
`endif

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-07-23 | CBB Team     | Initial version
// V1.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
