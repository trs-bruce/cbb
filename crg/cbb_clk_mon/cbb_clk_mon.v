// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/20
// Description  : Single-channel clock stop, frequency offset and duty-cycle range monitoring.
// =====================================================================================================================

`ifndef CBB_CLK_MON_V
`define CBB_CLK_MON_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CLK_MON_CHANNEL
// Assumptions  : clk_ref must run continuously; duty-cycle detection requires the monitored clock frequency to be no higher than 1/16 of the reference clock frequency
// ---------------------------------------------------------------------------------------------------------------------
module CBB_CLK_MON_CHANNEL
   #(
    parameter integer meas_window_cycles          = 1024,
    parameter integer sync_stages                 = 3
    )
    (
   input wire                                    clk_ref,                      // Continuously running stable reference clock
   input wire                                    clk_mon,                      // Asynchronous monitored clock
   input wire                                    rst_n,                        // Active-low reset
   input wire                                    ref_rst_ready,                // Reference-domain reset release completion flag
   input wire                                    window_boundary,              // Common measurement window boundary pulse
   input wire      [31:0]                        stop_cfg,                     // Stop detection configuration word
   input wire      [31:0]                        freq_cfg,                     // Frequency detection configuration word
   input wire      [15:0]                        duty_cfg,                     // Duty-cycle detection configuration word
   input wire                                    alarm_clr,                    // Per-channel alarm clear
   output reg                                    stop_alarm,                   // Sticky stop alarm
   output reg                                    freq_alarm,                   // Sticky frequency alarm
   output reg                                    duty_alarm                    // Sticky duty-cycle alarm
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam integer CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH
= (meas_window_cycles == 2147483647)
? 31 : $clog2(meas_window_cycles + 1);
localparam integer CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH
= 38;
localparam         [30:0] CBB_CLK_MON_CHANNEL_MEAS_WINDOW_VALUE
= meas_window_cycles[30:0];

// ---------------------------------------------------------------------------------------------------------------------
// Monitored-clock counting and CDC signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [sync_stages-1:0]             mon_rst_sync;
reg                [31:0]                        mon_binary_count;
reg                [31:0]                        mon_gray_count;
reg                [(sync_stages*32)-1:0]        gray_sync_pipe;
reg                [sync_stages-1:0]             level_sync_pipe;

wire                                             mon_rst_ready;
wire               [31:0]                        mon_binary_next;
wire               [31:0]                        mon_gray_next;
wire               [31:0]                        mon_gray_sync;
wire               [31:0]                        mon_count_ref;
wire                                             mon_level_sync;

// ---------------------------------------------------------------------------------------------------------------------
// Stop detection signals
// ---------------------------------------------------------------------------------------------------------------------
reg                                              stop_enable_d;
reg                                              stop_active;
reg                [30:0]                        stop_timeout_latched;
reg                [30:0]                        stop_idle_count;
reg                [31:0]                        stop_last_count;

wire                                             stop_cfg_enable;
wire               [30:0]                        stop_cfg_timeout;
wire               [30:0]                        stop_timeout_last;
wire                                             stop_fault_event;

// ---------------------------------------------------------------------------------------------------------------------
// Frequency detection signals
// ---------------------------------------------------------------------------------------------------------------------
reg                                              freq_enable_d;
reg                                              freq_active;
reg                                              freq_armed;
reg                [14:0]                        freq_tolerance_latched;
reg                [15:0]                        freq_expected_latched;
reg                [31:0]                        freq_baseline_count;

wire                                             freq_cfg_enable;
wire               [14:0]                        freq_cfg_tolerance;
wire               [15:0]                        freq_cfg_expected;
wire               [31:0]                        freq_delta_count;
wire               [16:0]                        freq_expected_ext;
wire               [16:0]                        freq_tolerance_ext;
wire               [16:0]                        freq_lower_bound;
wire               [16:0]                        freq_upper_sum;
wire               [15:0]                        freq_upper_bound;
wire                                             freq_fault_event;

// ---------------------------------------------------------------------------------------------------------------------
// Duty-cycle detection signals
// ---------------------------------------------------------------------------------------------------------------------
reg                                                             duty_enable_d;
reg                                                             duty_active;
reg                                                             duty_armed;
reg                                                             duty_cfg_valid_latched;
reg                [6:0]                                        duty_min_latched;
reg                [6:0]                                        duty_max_latched;
reg                [CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH-1:0]   duty_high_count;

wire                                                            duty_cfg_enable;
wire               [6:0]                                        duty_cfg_min;
wire               [6:0]                                        duty_cfg_max;
wire                                                            duty_cfg_reserved;
wire                                                            duty_cfg_valid_input;
wire               [CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH-1:0]   duty_high_count_next;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_high_count_ext;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_min_ext;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_max_ext;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_window_ext;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_high_scaled;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_min_scaled;
wire               [CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-1:0] duty_max_scaled;
wire                                                            duty_fault_event;

// ---------------------------------------------------------------------------------------------------------------------
// Gray-to-binary conversion
// ---------------------------------------------------------------------------------------------------------------------
function [31:0] gray_to_binary;
  input           [31:0]                        gray_value;
  integer bit_index;
  begin
    gray_to_binary[31] = gray_value[31];
    for (bit_index = 30; bit_index >= 0; bit_index = bit_index - 1) begin : BIT_INDEX_LOOP
      gray_to_binary[bit_index] = gray_to_binary[bit_index+1] ^ gray_value[bit_index];
    end
  end
endfunction

// ---------------------------------------------------------------------------------------------------------------------
// Monitored-clock counting and CDC combinational logic
// ---------------------------------------------------------------------------------------------------------------------
assign mon_rst_ready    = mon_rst_sync[sync_stages-1];
assign mon_binary_next  = mon_binary_count + 32'd1;
assign mon_gray_next    = mon_binary_next ^ (mon_binary_next >> 1);
assign mon_gray_sync    = gray_sync_pipe[(sync_stages*32)-1 -: 32];
assign mon_count_ref    = gray_to_binary(mon_gray_sync);
assign mon_level_sync   = level_sync_pipe[sync_stages-1];

// ---------------------------------------------------------------------------------------------------------------------
// Stop detection combinational logic
// ---------------------------------------------------------------------------------------------------------------------
assign stop_cfg_enable       = stop_cfg[31];
assign stop_cfg_timeout      = stop_cfg[30:0];
assign stop_timeout_last     = stop_timeout_latched - 1'b1;
assign stop_fault_event      = (stop_active == 1'b1) &&
                               (stop_cfg_enable == 1'b1) &&
                               (stop_timeout_latched != 31'd0) &&
                               (mon_count_ref == stop_last_count) &&
                               (stop_idle_count >= stop_timeout_last);

// ---------------------------------------------------------------------------------------------------------------------
// Frequency detection combinational logic
// ---------------------------------------------------------------------------------------------------------------------
assign freq_cfg_enable       = freq_cfg[31];
assign freq_cfg_tolerance    = freq_cfg[30:16];
assign freq_cfg_expected     = freq_cfg[15:0];
assign freq_delta_count      = mon_count_ref - freq_baseline_count;
assign freq_expected_ext     = {1'b0, freq_expected_latched};
assign freq_tolerance_ext    = {2'b00, freq_tolerance_latched};
assign freq_lower_bound      = (freq_expected_ext >= freq_tolerance_ext)
                               ? (freq_expected_ext - freq_tolerance_ext) : 17'd0;
assign freq_upper_sum   = freq_expected_ext + freq_tolerance_ext;
assign freq_upper_bound = (freq_upper_sum > 17'd65535) ? 16'hffff : freq_upper_sum[15:0];
assign freq_fault_event = (freq_active == 1'b1) &&
                          (freq_cfg_enable == 1'b1) &&
                          (freq_armed == 1'b1) &&
                          (window_boundary == 1'b1) &&
                          ((freq_delta_count > 32'd65535) ||
                          (freq_delta_count < {15'd0, freq_lower_bound}) ||
                          (freq_delta_count > {16'd0, freq_upper_bound}));

// ---------------------------------------------------------------------------------------------------------------------
// Duty-cycle detection combinational logic
// ---------------------------------------------------------------------------------------------------------------------
assign duty_cfg_enable       = duty_cfg[15];
assign duty_cfg_min          = duty_cfg[14:8];
assign duty_cfg_max          = duty_cfg[7:1];
assign duty_cfg_reserved     = duty_cfg[0];
assign duty_cfg_valid_input  = (duty_cfg_reserved == 1'b0) &&
                               (duty_cfg_min <= duty_cfg_max) &&
                               (duty_cfg_max <= 7'd100);
assign duty_high_count_next  = duty_high_count +
                               {{(CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH-1){1'b0}}, mon_level_sync};
assign duty_high_count_ext   = {{(CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-
                               CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH){1'b0}}, duty_high_count_next};
assign duty_min_ext     = {{(CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-7){1'b0}}, duty_min_latched};
assign duty_max_ext     = {{(CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-7){1'b0}}, duty_max_latched};
assign duty_window_ext  = {{(CBB_CLK_MON_CHANNEL_DUTY_PRODUCT_WIDTH-31){1'b0}},
                          CBB_CLK_MON_CHANNEL_MEAS_WINDOW_VALUE};
assign duty_high_scaled = duty_high_count_ext * 38'd100;
assign duty_min_scaled  = duty_window_ext * duty_min_ext;
assign duty_max_scaled  = duty_window_ext * duty_max_ext;
assign duty_fault_event = (duty_active == 1'b1) &&
                          (duty_cfg_enable == 1'b1) &&
                          (duty_armed == 1'b1) &&
                          (duty_cfg_valid_latched == 1'b1) &&
                          (window_boundary == 1'b1) &&
                          ((duty_high_scaled < duty_min_scaled) ||
                          (duty_high_scaled > duty_max_scaled));

// ---------------------------------------------------------------------------------------------------------------------
// Monitored-domain reset synchronous release and free-running counting
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_mon or negedge rst_n) begin : MON_RST_SYNC_PROC
  if (rst_n == 1'b0) begin
    mon_rst_sync <= {sync_stages{1'b0}};
  end else begin
    mon_rst_sync <= {mon_rst_sync[sync_stages-2:0], 1'b1};
  end
end

always @(posedge clk_mon or negedge rst_n) begin : MON_BINARY_COUNT_PROC
  if (rst_n == 1'b0) begin
    mon_binary_count <= 32'd0;
  end else if (mon_rst_ready == 1'b0) begin
    mon_binary_count <= 32'd0;
  end else begin
    mon_binary_count <= mon_binary_next;
  end
end

always @(posedge clk_mon or negedge rst_n) begin : MON_GRAY_COUNT_PROC
  if (rst_n == 1'b0) begin
    mon_gray_count <= 32'd0;
  end else if (mon_rst_ready == 1'b0) begin
    mon_gray_count <= 32'd0;
  end else begin
    mon_gray_count <= mon_gray_next;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Gray count and clock level synchronization to the reference clock domain
// By specification, clk_mon serves as both the counting clock and the duty-cycle level sampling source; the general rule is waived only for this data usage of the clock.
// ---------------------------------------------------------------------------------------------------------------------
// spyglass disable_block STARC05-1.4.3.4
always @(posedge clk_ref or negedge rst_n) begin : GRAY_SYNC_PIPE_PROC
  if (rst_n == 1'b0) begin
    gray_sync_pipe <= {(sync_stages*32){1'b0}};
  end else begin
    gray_sync_pipe <= {gray_sync_pipe[((sync_stages-1)*32)-1:0], mon_gray_count};
  end
end

always @(posedge clk_ref or negedge rst_n) begin : LEVEL_SYNC_PIPE_PROC
  if (rst_n == 1'b0) begin
    level_sync_pipe <= {sync_stages{1'b0}};
  end else begin
    level_sync_pipe <= {level_sync_pipe[sync_stages-2:0], clk_mon};
  end
end
// spyglass enable_block STARC05-1.4.3.4

// ---------------------------------------------------------------------------------------------------------------------
// Stop detection state
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_ref or negedge rst_n) begin : STOP_ENABLE_DELAY_PROC
  if (rst_n == 1'b0) begin
    stop_enable_d <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_enable_d <= 1'b0;
  end else begin
    stop_enable_d <= stop_cfg_enable;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : STOP_ACTIVE_PROC
  if (rst_n == 1'b0) begin
    stop_active <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_active <= 1'b0;
  end else if (stop_cfg_enable == 1'b0) begin
    stop_active <= 1'b0;
  end else if (stop_enable_d == 1'b0) begin
    stop_active <= 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : STOP_TIMEOUT_LATCH_PROC
  if (rst_n == 1'b0) begin
    stop_timeout_latched <= 31'd0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_timeout_latched <= 31'd0;
  end else if ((stop_cfg_enable == 1'b1) && (stop_enable_d == 1'b0)) begin
    stop_timeout_latched <= stop_cfg_timeout;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : STOP_IDLE_COUNT_PROC
  if (rst_n == 1'b0) begin
    stop_idle_count <= 31'd0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_idle_count <= 31'd0;
  end else if (stop_cfg_enable == 1'b0) begin
    stop_idle_count <= 31'd0;
  end else if (stop_enable_d == 1'b0) begin
    stop_idle_count <= 31'd0;
  end else if ((stop_active == 1'b1) && (mon_count_ref != stop_last_count)) begin
    stop_idle_count <= 31'd0;
  end else if ((stop_active == 1'b1) &&
    (stop_timeout_latched != 31'd0) &&
    (stop_idle_count < stop_timeout_latched)) begin
    stop_idle_count <= stop_idle_count + 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : STOP_LAST_COUNT_PROC
  if (rst_n == 1'b0) begin
    stop_last_count <= 32'd0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_last_count <= 32'd0;
  end else if (stop_cfg_enable == 1'b0) begin
    stop_last_count <= mon_count_ref;
  end else if (stop_enable_d == 1'b0) begin
    stop_last_count <= mon_count_ref;
  end else if ((stop_active == 1'b1) && (mon_count_ref != stop_last_count)) begin
    stop_last_count <= mon_count_ref;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : STOP_ALARM_PROC
  if (rst_n == 1'b0) begin
    stop_alarm <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    stop_alarm <= 1'b0;
  end else if (stop_fault_event == 1'b1) begin
    stop_alarm <= 1'b1;
  end else if (alarm_clr == 1'b1) begin
    stop_alarm <= 1'b0;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Frequency detection state
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_ref or negedge rst_n) begin : FREQ_ENABLE_DELAY_PROC
  if (rst_n == 1'b0) begin
    freq_enable_d <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_enable_d <= 1'b0;
  end else begin
    freq_enable_d <= freq_cfg_enable;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_ACTIVE_PROC
  if (rst_n == 1'b0) begin
    freq_active <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_active <= 1'b0;
  end else if (freq_cfg_enable == 1'b0) begin
    freq_active <= 1'b0;
  end else if (freq_enable_d == 1'b0) begin
    freq_active <= 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_ARMED_PROC
  if (rst_n == 1'b0) begin
    freq_armed <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_armed <= 1'b0;
  end else if (freq_cfg_enable == 1'b0) begin
    freq_armed <= 1'b0;
  end else if (freq_enable_d == 1'b0) begin
    freq_armed <= 1'b0;
  end else if ((freq_active == 1'b1) && (window_boundary == 1'b1)) begin
    freq_armed <= 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_TOLERANCE_LATCH_PROC
  if (rst_n == 1'b0) begin
    freq_tolerance_latched <= 15'd0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_tolerance_latched <= 15'd0;
  end else if ((freq_cfg_enable == 1'b1) && (freq_enable_d == 1'b0)) begin
    freq_tolerance_latched <= freq_cfg_tolerance;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_EXPECTED_LATCH_PROC
  if (rst_n == 1'b0) begin
    freq_expected_latched <= 16'd0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_expected_latched <= 16'd0;
  end else if ((freq_cfg_enable == 1'b1) && (freq_enable_d == 1'b0)) begin
    freq_expected_latched <= freq_cfg_expected;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_BASELINE_COUNT_PROC
  if (rst_n == 1'b0) begin
    freq_baseline_count <= 32'd0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_baseline_count <= 32'd0;
  end else if (freq_cfg_enable == 1'b0) begin
    freq_baseline_count <= mon_count_ref;
  end else if (freq_enable_d == 1'b0) begin
    freq_baseline_count <= mon_count_ref;
  end else if ((freq_active == 1'b1) && (window_boundary == 1'b1)) begin
    freq_baseline_count <= mon_count_ref;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : FREQ_ALARM_PROC
  if (rst_n == 1'b0) begin
    freq_alarm <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    freq_alarm <= 1'b0;
  end else if (freq_fault_event == 1'b1) begin
    freq_alarm <= 1'b1;
  end else if (alarm_clr == 1'b1) begin
    freq_alarm <= 1'b0;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Duty-cycle detection state
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_ref or negedge rst_n) begin : DUTY_ENABLE_DELAY_PROC
  if (rst_n == 1'b0) begin
    duty_enable_d <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_enable_d <= 1'b0;
  end else begin
    duty_enable_d <= duty_cfg_enable;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_ACTIVE_PROC
  if (rst_n == 1'b0) begin
    duty_active <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_active <= 1'b0;
  end else if (duty_cfg_enable == 1'b0) begin
    duty_active <= 1'b0;
  end else if (duty_enable_d == 1'b0) begin
    duty_active <= 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_ARMED_PROC
  if (rst_n == 1'b0) begin
    duty_armed <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_armed <= 1'b0;
  end else if (duty_cfg_enable == 1'b0) begin
    duty_armed <= 1'b0;
  end else if (duty_enable_d == 1'b0) begin
    duty_armed <= 1'b0;
  end else if ((duty_active == 1'b1) && (window_boundary == 1'b1)) begin
    duty_armed <= 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_CFG_VALID_LATCH_PROC
  if (rst_n == 1'b0) begin
    duty_cfg_valid_latched <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_cfg_valid_latched <= 1'b0;
  end else if ((duty_cfg_enable == 1'b1) && (duty_enable_d == 1'b0)) begin
    duty_cfg_valid_latched <= duty_cfg_valid_input;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_MIN_LATCH_PROC
  if (rst_n == 1'b0) begin
    duty_min_latched <= 7'd0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_min_latched <= 7'd0;
  end else if ((duty_cfg_enable == 1'b1) && (duty_enable_d == 1'b0)) begin
    duty_min_latched <= duty_cfg_min;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_MAX_LATCH_PROC
  if (rst_n == 1'b0) begin
    duty_max_latched <= 7'd0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_max_latched <= 7'd0;
  end else if ((duty_cfg_enable == 1'b1) && (duty_enable_d == 1'b0)) begin
    duty_max_latched <= duty_cfg_max;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_HIGH_COUNT_PROC
  if (rst_n == 1'b0) begin
    duty_high_count <= {CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH{1'b0}};
  end else if (ref_rst_ready == 1'b0) begin
    duty_high_count <= {CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH{1'b0}};
  end else if (duty_cfg_enable == 1'b0) begin
    duty_high_count <= {CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH{1'b0}};
  end else if (duty_enable_d == 1'b0) begin
    duty_high_count <= {CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH{1'b0}};
  end else if ((duty_active == 1'b1) && (window_boundary == 1'b1)) begin
    duty_high_count <= {CBB_CLK_MON_CHANNEL_DUTY_COUNT_WIDTH{1'b0}};
  end else if ((duty_active == 1'b1) &&
    (duty_armed == 1'b1) &&
    (mon_level_sync == 1'b1)) begin
    duty_high_count <= duty_high_count + 1'b1;
  end
end

always @(posedge clk_ref or negedge rst_n) begin : DUTY_ALARM_PROC
  if (rst_n == 1'b0) begin
    duty_alarm <= 1'b0;
  end else if (ref_rst_ready == 1'b0) begin
    duty_alarm <= 1'b0;
  end else if (duty_fault_event == 1'b1) begin
    duty_alarm <= 1'b1;
  end else if (alarm_clr == 1'b1) begin
    duty_alarm <= 1'b0;
  end
end

endmodule

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026/08/20 | CBB Team     | Split single-channel monitoring logic from the CBB_CLK_MON top level
// V1.1         | 2026/08/21 | CBB Team     | Aligned internal parameter and port naming
// =====================================================================================================================

// =====================================================================================================================
// Copyright (c) 2026 TeraSilicon, Inc. All rights reserved.
// Module name  : CBB_CLK_MON
// Designer     : CBB Team
// Create Date  : 2026/08/19
// Description  : Multi-channel clock stop, frequency offset and duty-cycle range monitoring top level.
// Constraint   : clk_ref must be a continuously running stable reference clock.
// =====================================================================================================================

module CBB_CLK_MON
   #(
    parameter integer num_channels                = 4,                          // Number of monitored clock channels (1 to 16)
    parameter integer meas_window_cycles          = 1024,                       // Common measurement window for frequency and duty cycle (2 to 2^31-1)
    parameter integer sync_stages                 = 3                           // Number of synchronization stages for CDC and reset release (2 to 4)
    )
    (
   input wire                                    clk_ref,                      // Continuously running stable reference clock
   input wire                                    rst_n,                        // Active-low reset
   input wire      [num_channels-1:0]            clk_mon,                      // Asynchronous monitored clocks
   input wire      [(num_channels*32)-1:0]       stop_cfg,                     // Per-channel stop detection configuration word
   input wire      [(num_channels*32)-1:0]       freq_cfg,                     // Per-channel frequency detection configuration word
   input wire      [(num_channels*16)-1:0]       duty_cfg,                     // Per-channel duty-cycle detection configuration word
   input wire      [num_channels-1:0]            irq_mask,                     // Per-channel interrupt mask
   input wire      [num_channels-1:0]            alarm_clr,                    // Per-channel alarm clear
   output reg      [num_channels-1:0]            stop_alarm,                   // Per-channel sticky stop alarm
   output reg      [num_channels-1:0]            freq_alarm,                   // Per-channel sticky frequency alarm
   output reg      [num_channels-1:0]            duty_alarm,                   // Per-channel sticky duty-cycle alarm
   output wire     [num_channels-1:0]            alarm,                        // Per-channel aggregated alarm
   output wire                                   irq                           // Global interrupt for unmasked alarms
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam integer CBB_CLK_MON_WINDOW_COUNT_WIDTH
= (meas_window_cycles > 1)
? $clog2(meas_window_cycles) : 1;
localparam         [CBB_CLK_MON_WINDOW_COUNT_WIDTH-1:0] CBB_CLK_MON_WINDOW_COUNT_LAST
= meas_window_cycles[CBB_CLK_MON_WINDOW_COUNT_WIDTH-1:0] - 1'b1;

// ---------------------------------------------------------------------------------------------------------------------
// Internal signal declarations
// ---------------------------------------------------------------------------------------------------------------------
reg                [sync_stages-1:0]                       ref_rst_sync;
reg                [CBB_CLK_MON_WINDOW_COUNT_WIDTH-1:0]    window_count;

wire                                             ref_rst_ready;
wire                                             window_boundary;
wire               [num_channels-1:0]            stop_alarm_int;
wire               [num_channels-1:0]            freq_alarm_int;
wire               [num_channels-1:0]            duty_alarm_int;

assign ref_rst_ready    = ref_rst_sync[sync_stages-1];
assign window_boundary  = (window_count == CBB_CLK_MON_WINDOW_COUNT_LAST);
assign alarm            = stop_alarm | freq_alarm | duty_alarm;
assign irq              = |(alarm & (~irq_mask));


// synopsys translate_off
initial begin : PARAM_CHECK_PROC
  if ((num_channels < 1) || (num_channels > 16)) begin
    $fatal(1, "CBB_CLK_MON num_channels must be in the range 1 to 16, got %0d", num_channels);
  end
  if ((meas_window_cycles < 2) || (meas_window_cycles > 2147483647)) begin
    $fatal(1, "CBB_CLK_MON meas_window_cycles must be in the range 2 to 2147483647, got %0d",
    meas_window_cycles);
  end
  if ((sync_stages < 2) || (sync_stages > 4)) begin
    $fatal(1, "CBB_CLK_MON sync_stages must be in the range 2 to 4, got %0d", sync_stages);
  end
end
// synopsys translate_on

// ---------------------------------------------------------------------------------------------------------------------
// Reference-domain reset synchronous release
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_ref or negedge rst_n) begin : REF_RST_SYNC_PROC
  if (rst_n == 1'b0) begin
    ref_rst_sync <= {sync_stages{1'b0}};
  end else begin
    ref_rst_sync <= {ref_rst_sync[sync_stages-2:0], 1'b1};
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Common measurement window
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_ref or negedge rst_n) begin : WINDOW_COUNT_PROC
  if (rst_n == 1'b0) begin
    window_count <= {CBB_CLK_MON_WINDOW_COUNT_WIDTH{1'b0}};
  end else if (ref_rst_ready == 1'b0) begin
    window_count <= {CBB_CLK_MON_WINDOW_COUNT_WIDTH{1'b0}};
  end else if (window_boundary == 1'b1) begin
    window_count <= {CBB_CLK_MON_WINDOW_COUNT_WIDTH{1'b0}};
  end else begin
    window_count <= window_count + 1'b1;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Top-level typed alarms retain reg port attributes; internal channels are aggregated through separate wires
// ---------------------------------------------------------------------------------------------------------------------
always @(*) begin : STOP_ALARM_OUTPUT_PROC
  stop_alarm = stop_alarm_int;
end

always @(*) begin : FREQ_ALARM_OUTPUT_PROC
  freq_alarm = freq_alarm_int;
end

always @(*) begin : DUTY_ALARM_OUTPUT_PROC
  duty_alarm = duty_alarm_int;
end

// ---------------------------------------------------------------------------------------------------------------------
// Channel monitoring instances
// ---------------------------------------------------------------------------------------------------------------------
generate
  genvar channel_index;
  for (channel_index = 0; channel_index < num_channels; channel_index = channel_index + 1) begin : CHANNEL_LOOP
    wire           [31:0]                        channel_stop_cfg;
    wire           [31:0]                        channel_freq_cfg;
    wire           [15:0]                        channel_duty_cfg;

    assign channel_stop_cfg       = stop_cfg[(channel_index*32) +: 32];
    assign channel_freq_cfg       = freq_cfg[(channel_index*32) +: 32];
    assign channel_duty_cfg       = duty_cfg[(channel_index*16) +: 16];

    CBB_CLK_MON_CHANNEL
    #(
    .meas_window_cycles                ( meas_window_cycles                    ),
    .sync_stages                       ( sync_stages                           )
    )
    U_CBB_CLK_MON_CHANNEL
    (
    .clk_ref                           ( clk_ref                               ),
    .clk_mon                           ( clk_mon[channel_index]                ),
    .rst_n                             ( rst_n                                 ),
    .ref_rst_ready                     ( ref_rst_ready                         ),
    .window_boundary                   ( window_boundary                       ),
    .stop_cfg                          ( channel_stop_cfg                      ),
    .freq_cfg                          ( channel_freq_cfg                      ),
    .duty_cfg                          ( channel_duty_cfg                      ),
    .alarm_clr                         ( alarm_clr[channel_index]              ),
    .stop_alarm                        ( stop_alarm_int[channel_index]         ),
    .freq_alarm                        ( freq_alarm_int[channel_index]         ),
    .duty_alarm                        ( duty_alarm_int[channel_index]         )
    );
  end
endgenerate

endmodule
`endif

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026/08/19 | CBB Team     | Initial version
// V1.1         | 2026/08/20 | CBB Team     | Split monitoring logic by channel; top-level interface and functionality unchanged
// V1.2         | 2026/08/21 | CBB Team     | Aligned top-level parameter and port naming
// V1.3         | 2026/08/24 | CBB Team     | Merged top-level and channel modules into a single RTL file; logic unchanged
// V1.4         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
// End of file
// =====================================================================================================================
