// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/13
// Description  : Glitch-free clock switching between two asynchronous input clocks with dual-domain synchronization and break-before-make behavior.
// =====================================================================================================================
`ifndef CBB_CRG_CLKSW_V
`define CBB_CRG_CLKSW_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_CLKSW
// Assumptions  : Both input clocks must keep toggling during a normal switch; asynchronous assertion of reset may truncate the current high pulse
// ---------------------------------------------------------------------------------------------------------------------
`ifndef FPGA_EN_CG
`define FPGA_EN_CG 0
`endif
module CBB_CRG_CLKSW
   (
   input wire                                    clk_s0,                       // Asynchronous input clock 0
   input wire                                    clk_s1,                       // Asynchronous input clock 1
   input wire                                    sel,                          // Asynchronous select input: 0 selects clock 0, 1 selects clock 1
   input wire                                    rst_s0_n,                     // Clock 0 domain active-low reset, asynchronous assert, synchronous release
   input wire                                    rst_s1_n,                     // Clock 1 domain active-low reset, asynchronous assert, synchronous release
   output wire                                   clk_out                       // Glitch-free switched clock output
   );

wire                                             clk0_req;
wire                                             clk1_req;
wire                                             clk0_req_sync;
wire                                             clk1_req_sync;
wire                                             clk0_gated;
wire                                             clk1_gated;
reg                                              clk0_gate_en;
reg                                              clk1_gate_en;

// ---------------------------------------------------------------------------------------------------------------------
// Cross-interlocked requests
// The target path is allowed to enter its own domain's synchronization chain only when the select is active
// and the opposite side's final gate enable has already been turned off.
// ---------------------------------------------------------------------------------------------------------------------
assign clk0_req         = (~sel) & (~clk1_gate_en);
assign clk1_req         = sel  & (~clk0_gate_en);

// ---------------------------------------------------------------------------------------------------------------------
// Clock 0 domain control synchronization and safe gating
// Reuses CBB_CDC_LVL to perform two-stage rising-edge synchronization of qualified requests; a falling-edge register produces the final gating state.
// ---------------------------------------------------------------------------------------------------------------------
CBB_CDC_LVL
#(
.STAGES                                ( 2                                     )
)
U_CBB_CDC_LVL_0
(
.clk_d                                 ( clk_s0                                ),
.rst_d_n                               ( rst_s0_n                              ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( clk0_req                              ),
.test                                  ( 1'b0                                  ),
.data_d                                ( clk0_req_sync                         )
);

always @(negedge clk_s0 or negedge rst_s0_n)
begin : CLK0_GATE_ENABLE_PROC
  if (rst_s0_n == 1'b0)
  begin
    clk0_gate_en        <= 1'b0;
  end
  else
  begin
    clk0_gate_en        <= clk0_req_sync;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Clock 1 domain control synchronization and safe gating
// ---------------------------------------------------------------------------------------------------------------------
CBB_CDC_LVL
#(
.STAGES                                ( 2                                     )
)
U_CBB_CDC_LVL_1
(
.clk_d                                 ( clk_s1                                ),
.rst_d_n                               ( rst_s1_n                              ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( clk1_req                              ),
.test                                  ( 1'b0                                  ),
.data_d                                ( clk1_req_sync                         )
);

always @(negedge clk_s1 or negedge rst_s1_n)
begin : CLK1_GATE_ENABLE_PROC
  if (rst_s1_n == 1'b0)
  begin
    clk1_gate_en        <= 1'b0;
  end
  else
  begin
    clk1_gate_en        <= clk1_req_sync;
  end
end


CBB_CELL_ICG
#(
.NO_BYP                                ( `FPGA_EN_CG                           )
)
U_CELL_ICG_0
(
.TE                                    ( 1'b0                                  ),
.CK                                    ( clk_s0                                ),
.E                                     ( clk0_gate_en                          ),
.ECK                                   ( clk0_gated                            )
);

CBB_CELL_ICG
#(
.NO_BYP                                ( `FPGA_EN_CG                           )
)
U_CELL_ICG_1
(
.TE                                    ( 1'b0                                  ),
.CK                                    ( clk_s1                                ),
.E                                     ( clk1_gate_en                          ),
.ECK                                   ( clk1_gated                            )
);

CBB_CELL_CKOR2
U_CBB_CELL_CKOR2
(
.I0                                    ( clk0_gated                            ),
.I1                                    ( clk1_gated                            ),
.O                                     ( clk_out                               )
);

endmodule
`endif

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | CBB Team     | Column alignment and comment/internal signal naming convention cleanup (no functional change)
// V2.0         | 2026-09-24 | CBB Team     | Decoupled from the process technology by instantiating the standard ICG
// V2.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
// End of file
// =====================================================================================================================
