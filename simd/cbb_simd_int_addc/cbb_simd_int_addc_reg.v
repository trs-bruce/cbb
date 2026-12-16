// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with direct per-lane carry input and output.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADDC_REG_V
`define CBB_SIMD_INT_ADDC_REG_V

module CBB_SIMD_INT_ADDC_REG
  #(
   parameter DATA_WIDTH                          = 32,                         // Total vector width
   parameter LANE_NUM                            = 4                           // Fixed lane count
   )
   (
   input                                         clk,                          // System clock
   input                                         rst_n,                        // Asynchronous active-low reset
   input           [DATA_WIDTH-1:0]              a,                            // Vector operand A
   input           [DATA_WIDTH-1:0]              b,                            // Vector operand B
   input           [LANE_NUM-1:0]                cin,                          // Per-lane carry inputs
   output reg      [DATA_WIDTH-1:0]              z,                            // Registered per-lane sum
   output reg      [LANE_NUM-1:0]                cout                          // Registered per-lane carry outputs
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [DATA_WIDTH-1:0]              a_d1;
reg                [DATA_WIDTH-1:0]              b_d1;
reg                [LANE_NUM-1:0]                cin_d1;
wire               [DATA_WIDTH-1:0]              z_d;
wire               [LANE_NUM-1:0]                cout_d;

// ---------------------------------------------------------------------------------------------------------------------
// Input registers
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : INPUT_REG_PROC
  if (rst_n == 1'b0)
  begin
    a_d1                <= {DATA_WIDTH{1'b0}};
    b_d1                <= {DATA_WIDTH{1'b0}};
    cin_d1              <= {LANE_NUM{1'b0}};
  end
  else
  begin
    a_d1                <= a;
    b_d1                <= b;
    cin_d1              <= cin;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Combinational core
// ---------------------------------------------------------------------------------------------------------------------
CBB_SIMD_INT_ADDC
  #(
   .DATA_WIDTH                         (DATA_WIDTH                             ),
   .LANE_NUM                           (LANE_NUM                               )
   )
   U_CBB_SIMD_INT_ADDC
   (
   .a                                  (a_d1                                   ),
   .b                                  (b_d1                                   ),
   .cin                                (cin_d1                                 ),
   .z                                  (z_d                                    ),
   .cout                               (cout_d                                 )
   );

// ---------------------------------------------------------------------------------------------------------------------
// Output registers
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUTPUT_REG_PROC
  if (rst_n == 1'b0)
  begin
    z                   <= {DATA_WIDTH{1'b0}};
    cout                <= {LANE_NUM{1'b0}};
  end
  else
  begin
    z                   <= z_d;
    cout                <= cout_d;
  end
end

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-15 | CBB Team     | Initial registered fixed-lane implementation
// =====================================================================================================================
