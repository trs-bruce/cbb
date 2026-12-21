// ======================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/09/24
// Description  : Synthesis wrapper for CBB_SIMD_INT_SUM_RED.
//                Registers inputs/outputs (2-cycle latency) for timing closure: data_i sampled at the
//                first clk edge, the combinational adder tree settles between edges, sum_o updates at
//                the second edge. Parameter guards live in the core (elaboration-time $finish, ignored
//                by synthesis), so the wrapper inherits them and needs no checks of its own.
// ======================================================================================================================

`ifndef CBB_SIMD_INT_SUM_RED_WRAPPER_V
`define CBB_SIMD_INT_SUM_RED_WRAPPER_V

`default_nettype none

module CBB_SIMD_INT_SUM_RED_WRAPPER
  #(
   parameter integer NUM_INPUTS                  = 8,                          // Number of input vector elements (2~64)
   parameter integer INPUT_WIDTH                 = 16                          // Bit width per input element (2~64)
   )
   (
   input wire                                              clk,                // System clock
   input wire                                              rst_n,              // Async reset (active low)
   input wire      [NUM_INPUTS*INPUT_WIDTH-1:0]            data_i,             // Input packed SIMD data vector bus
   output reg      [INPUT_WIDTH+$clog2(NUM_INPUTS)-1:0]    sum_o               // Output full-precision sum scalar
   );

// ----------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ----------------------------------------------------------------------------------------------------------------------
reg                [NUM_INPUTS*INPUT_WIDTH-1:0]            din_reg;            // Registered input vector (stage 1)
wire               [INPUT_WIDTH+$clog2(NUM_INPUTS)-1:0]    dout_comb;          // Combinational sum from core

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : INPUT_REG_PROC
  if (rst_n == 1'b0)
    din_reg           <= {(NUM_INPUTS*INPUT_WIDTH){1'b0}};
  else
    din_reg           <= data_i;
end

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
CBB_SIMD_INT_SUM_RED
#(
.NUM_INPUTS                            ( NUM_INPUTS                            ),
.INPUT_WIDTH                           ( INPUT_WIDTH                           )
)
U_CBB_SIMD_INT_SUM_RED
(
.data_i                                ( din_reg                               ),
.sum_o                                 ( dout_comb                             )
);

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUTPUT_REG_PROC
  if (rst_n == 1'b0)
    sum_o             <= {(INPUT_WIDTH+$clog2(NUM_INPUTS)){1'b0}};
  else
    sum_o             <= dout_comb;
end

endmodule
`endif
`default_nettype wire
// ======================================================================================================================
// Modified history
// ----------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-24 | shiori       | Initial version (synthesis wrapper, 2-cycle registered pipeline)
// ======================================================================================================================
// End
// ======================================================================================================================
