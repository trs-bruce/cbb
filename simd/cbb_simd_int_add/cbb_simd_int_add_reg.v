// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with per-lane truncation or saturation.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADD_REG_V
`define CBB_SIMD_INT_ADD_REG_V

module CBB_SIMD_INT_ADD_REG
  #(
   parameter DATA_WIDTH                          = 32,                         // Total vector width
   parameter LANE_NUM                            = 4,                          // Fixed lane count
   parameter SAT_MODE                            = 1                           // 0: truncate, 1: saturate
   )
   (
   input                                         clk,                          // System clock
   input                                         rst_n,                        // Asynchronous active-low reset
   input           [DATA_WIDTH-1:0]              a,                            // Vector operand A
   input           [DATA_WIDTH-1:0]              b,                            // Vector operand B
   input                                         tc_mode,                      // 0: unsigned, 1: two's complement
   output reg      [DATA_WIDTH-1:0]              z                             // Registered per-lane sum
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [DATA_WIDTH-1:0]              a_d1;
reg                [DATA_WIDTH-1:0]              b_d1;
reg                                              tc_mode_d1;
wire               [DATA_WIDTH-1:0]              z_d;

// ---------------------------------------------------------------------------------------------------------------------
// Input registers
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : INPUT_REG_PROC
  if (rst_n == 1'b0)
  begin
    a_d1                <= {DATA_WIDTH{1'b0}};
    b_d1                <= {DATA_WIDTH{1'b0}};
    tc_mode_d1          <= 1'b0;
  end
  else
  begin
    a_d1                <= a;
    b_d1                <= b;
    tc_mode_d1          <= tc_mode;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Combinational core
// ---------------------------------------------------------------------------------------------------------------------
CBB_SIMD_INT_ADD
  #(
   .DATA_WIDTH                         (DATA_WIDTH                             ),
   .LANE_NUM                           (LANE_NUM                               ),
   .SAT_MODE                           (SAT_MODE                               )
   )
   U_CBB_SIMD_INT_ADD
   (
   .a                                  (a_d1                                   ),
   .b                                  (b_d1                                   ),
   .tc_mode                            (tc_mode_d1                             ),
   .z                                  (z_d                                    )
   );

// ---------------------------------------------------------------------------------------------------------------------
// Output register
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUTPUT_REG_PROC
  if (rst_n == 1'b0)
    z                   <= {DATA_WIDTH{1'b0}};
  else
    z                   <= z_d;
end

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-15 | CBB Team     | Initial registered fixed-lane implementation
// =====================================================================================================================
