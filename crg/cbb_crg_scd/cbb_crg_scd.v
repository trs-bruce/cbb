// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/13
// Description  : Parameterized static integer clock division with even and odd divide ratios and a divide-cycle enable output.
// =====================================================================================================================

`ifndef CBB_CRG_SCD_V
`define CBB_CRG_SCD_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_SCD
// Assumptions  : DIVISOR is between 2 and 65535
// ---------------------------------------------------------------------------------------------------------------------
module CBB_CRG_SCD
  #(
   parameter integer DIVISOR                     = 2                           // Static integer divide ratio (2 to 65535)
   )
   (
   input wire                                    clk,                          // Input reference clock
   input wire                                    rst_n,                        // Active-low reset after external conditioning
   output reg                                    clk_out,                      // Registered divided clock output
   output reg                                    div_en                        // Divide-cycle enable in the input clock domain
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam integer                               CNT_WIDTH      = (DIVISOR >= 2) ? $clog2(DIVISOR) : 1;
localparam integer                               HIGH_CYCLES    = DIVISOR / 2;
localparam integer                               LOW_CYCLES     = DIVISOR - HIGH_CYCLES;
localparam         [CNT_WIDTH-1:0]               DIV_CNT_MAX    = DIVISOR[CNT_WIDTH-1:0] - 1'b1;
localparam         [CNT_WIDTH-1:0]               LOW_LAST_CNT   = LOW_CYCLES[CNT_WIDTH-1:0] - 1'b1;
localparam         [CNT_WIDTH-1:0]               DIV_EN_CNT     = (LOW_CYCLES > 1) ? (LOW_LAST_CNT - 1'b1) : DIV_CNT_MAX;

// ---------------------------------------------------------------------------------------------------------------------
// Internal signal declarations
// ---------------------------------------------------------------------------------------------------------------------
reg                [CNT_WIDTH-1:0]               div_cnt;

wire                                             div_cnt_last;

assign div_cnt_last     = (div_cnt == DIV_CNT_MAX);

// ---------------------------------------------------------------------------------------------------------------------
// Phase counter
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : DIV_CNT_PROC
  if (rst_n == 1'b0)
  begin
    div_cnt             <= DIV_CNT_MAX;
  end
  else if (div_cnt_last == 1'b1)
  begin
    div_cnt             <= {CNT_WIDTH{1'b0}};
  end
  else
  begin
    div_cnt             <= div_cnt + 1'b1;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Divided clock output register
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUT_CLK_PROC
  if (rst_n == 1'b0)
  begin
    clk_out             <= 1'b0;
  end
  else if (div_cnt_last == 1'b1)
  begin
    clk_out             <= 1'b0;
  end
  else if (div_cnt == LOW_LAST_CNT)
  begin
    clk_out             <= 1'b1;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Divide-cycle enable output register
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : OUT_DIV_EN_PROC
  if (rst_n == 1'b0)
  begin
    div_en              <= 1'b0;
  end
  else if (div_cnt == DIV_EN_CNT)
  begin
    div_en              <= 1'b1;
  end
  else
  begin
    div_en              <= 1'b0;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_CRG_SCD_ASSERT_ON
    `include "cbb_crg_scd_assert.sv"
  `endif
`endif

endmodule
`endif


// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | CBB Team     | Column alignment and comment/internal signal naming convention cleanup (no functional change)
// V2.0         | 2026-09-24 | CBB Team     | Assertions switched to an included SV file with `ifndef conditional compilation (parameter check logic and functionality unchanged)
// V2.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
// End of file
// =====================================================================================================================
