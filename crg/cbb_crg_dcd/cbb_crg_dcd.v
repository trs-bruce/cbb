// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/24
// Description  : Register-configurable dynamic integer clock divider with atomic CDC, controlled clock stopping and glitch-free path switching.
// =====================================================================================================================

`ifndef CBB_CRG_DCD_V
`define CBB_CRG_DCD_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_DCD
// Assumptions  : DIV_WIDTH is 2 to 32, RESET_DIV fits within DIV_WIDTH bits, F_SYNC_TYPE is at least 2
// ---------------------------------------------------------------------------------------------------------------------
module CBB_CRG_DCD
  #(
   parameter integer                             DIV_WIDTH      = 16,
   parameter       [31:0]                        RESET_DIV      = 32'd1,
   parameter integer                             F_SYNC_TYPE    = 2
   )
   (
   input wire                                    clk_s,                        // Source clock domain clock
   input wire                                    rst_s_n,                      // Active-low reset in the source clock domain
   input wire      [DIV_WIDTH-1:0]               divisor_s,                    // Divide ratio to be configured (source clock domain)
   input wire                                    send_s,                       // Divide configuration request, active high
   output reg                                    busy_s,                       // Divide ratio switching in progress
   output reg                                    done_s,                       // Divide switching completion pulse
   output reg                                    error_s,                      // Busy/illegal configuration rejection indication
   output reg      [DIV_WIDTH-1:0]               divisor_active_s,             // Currently active divide ratio (source clock domain)
   input wire                                    clk_d,                        // Destination clock domain clock
   input wire                                    rst_d_n,                      // Active-low reset in the destination clock domain
   output reg                                    div_en_d,                     // Divide-cycle enable (destination clock domain)
   output wire                                   clk_out                       // Divided clock output
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam         [31:0]                        DIV_VALUE_MASK           = 32'hffff_ffff >> (32-DIV_WIDTH);
localparam         [DIV_WIDTH-1:0]               DIV_ONE                  = {{(DIV_WIDTH-1){1'b0}}, 1'b1};
localparam         [DIV_WIDTH-1:0]               DIV_TWO                  = {{(DIV_WIDTH-2){1'b0}}, 2'b10};
localparam         [2:0]                         STATE_SETTLE             = 3'd0;
localparam         [2:0]                         STATE_WAIT_PHASE_LOW     = 3'd1;
localparam         [2:0]                         STATE_PREPARE            = 3'd2;
localparam         [2:0]                         STATE_FIRST_EDGE         = 3'd3;
localparam         [2:0]                         STATE_RUN                = 3'd4;
localparam         [2:0]                         STATE_WAIT_OUTPUT_LOW    = 3'd5;
localparam         [2:0]                         STATE_LOAD               = 3'd6;

// ---------------------------------------------------------------------------------------------------------------------
// Source-domain commands and status
// ---------------------------------------------------------------------------------------------------------------------
reg                [DIV_WIDTH-1:0]               request_payload;
reg                                              request_toggle;
reg                                              noop_pending;

wire                                             divisor_valid;
wire                                             send_accept_event;
wire                                             send_real_event;
wire                                             send_noop_event;
wire                                             send_reject_event;
wire                                             noop_complete_event;
wire                                             request_ack_sync;
wire                                             request_complete_event;

wire                                             request_toggle_sync;
reg                                              request_seen;
reg                                              request_ack;
reg                [DIV_WIDTH-1:0]               pending_ratio;
reg                                              update_pending;

reg                [2:0]                         curr_st;
reg                [2:0]                         next_st;
reg                [DIV_WIDTH+1:0]               safe_wait_count;
reg                [2:0]                         settle_rise_count;
reg                [DIV_WIDTH-1:0]               active_ratio;
reg                [DIV_WIDTH-1:0]               div_count;
reg                                              divided_clock;
reg                                              select_direct;
reg                                              output_gate_enable;

wire               [DIV_WIDTH-1:0]               active_effective_ratio;
wire               [DIV_WIDTH-1:0]               pending_effective_ratio;
wire               [DIV_WIDTH-1:0]               active_div_last;
wire               [DIV_WIDTH-1:0]               active_low_cycles;
wire               [DIV_WIDTH-1:0]               active_low_last;
wire               [DIV_WIDTH-1:0]               active_div_enable_count;
wire               [DIV_WIDTH+1:0]               safe_wait_limit;
wire                                             divided_rise_event;
wire                                             divided_fall_event;
wire                                             request_detect_event;
wire                                             switched_clock;

assign divisor_valid              = (divisor_s != {DIV_WIDTH{1'b0}});
assign send_accept_event          = send_s && !busy_s && divisor_valid;
assign send_real_event            = send_accept_event && (divisor_s != divisor_active_s);
assign send_noop_event            = send_accept_event && (divisor_s == divisor_active_s);
assign send_reject_event          = send_s && (busy_s || !divisor_valid);
assign noop_complete_event        = busy_s && noop_pending;
assign request_complete_event     = busy_s && !noop_pending &&
                                    (request_ack_sync == request_toggle);

always @(posedge clk_s or negedge rst_s_n)
begin : REQUEST_PAYLOAD_PROC
  if (rst_s_n == 1'b0)
  begin
    request_payload     <= RESET_DIV[DIV_WIDTH-1:0];
  end
  else if (send_real_event == 1'b1)
  begin
    request_payload     <= divisor_s;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : REQUEST_TOGGLE_PROC
  if (rst_s_n == 1'b0)
  begin
    request_toggle      <= 1'b0;
  end
  else if (send_real_event == 1'b1)
  begin
    request_toggle      <= ~request_toggle;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : BUSY_STATUS_PROC
  if (rst_s_n == 1'b0)
  begin
    busy_s              <= 1'b0;
  end
  else if ((request_complete_event == 1'b1) || (noop_complete_event == 1'b1))
  begin
    busy_s              <= 1'b0;
  end
  else if (send_accept_event == 1'b1)
  begin
    busy_s              <= 1'b1;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : DONE_EVENT_PROC
  if (rst_s_n == 1'b0)
  begin
    done_s              <= 1'b0;
  end
  else if ((request_complete_event == 1'b1) || (noop_complete_event == 1'b1))
  begin
    done_s              <= 1'b1;
  end
  else
  begin
    done_s              <= 1'b0;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : ERROR_EVENT_PROC
  if (rst_s_n == 1'b0)
  begin
    error_s             <= 1'b0;
  end
  else
  begin
    error_s             <= send_reject_event;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : NOOP_PENDING_PROC
  if (rst_s_n == 1'b0)
  begin
    noop_pending        <= 1'b0;
  end
  else if (noop_complete_event == 1'b1)
  begin
    noop_pending        <= 1'b0;
  end
  else if (send_noop_event == 1'b1)
  begin
    noop_pending        <= 1'b1;
  end
end

always @(posedge clk_s or negedge rst_s_n)
begin : ACTIVE_DIVISOR_PROC
  if (rst_s_n == 1'b0)
  begin
    divisor_active_s    <= RESET_DIV[DIV_WIDTH-1:0];
  end
  else if (request_complete_event == 1'b1)
  begin
    divisor_active_s    <= request_payload;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Request and acknowledge CDC
// ---------------------------------------------------------------------------------------------------------------------

CBB_CDC_LVL
#(
.STAGES                                ( F_SYNC_TYPE                           )
)
U_CBB_CDC_LVL_0
(
.clk_d                                 ( clk_d                                 ),
.rst_d_n                               ( rst_d_n                               ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( request_toggle                        ),
.test                                  ( 1'b0                                  ),
.data_d                                ( request_toggle_sync                   )
);

CBB_CDC_LVL
#(
.STAGES                                ( F_SYNC_TYPE                           )
)
U_CBB_CDC_LVL_1
(
.clk_d                                 ( clk_s                                 ),
.rst_d_n                               ( rst_s_n                               ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( request_ack                           ),
.test                                  ( 1'b0                                  ),
.data_d                                ( request_ack_sync                      )
);

// ---------------------------------------------------------------------------------------------------------------------
// Destination-domain status and phase signals
// ---------------------------------------------------------------------------------------------------------------------

assign active_effective_ratio     = (active_ratio == DIV_ONE) ? DIV_TWO : active_ratio;
assign pending_effective_ratio    = (pending_ratio == DIV_ONE) ? DIV_TWO : pending_ratio;
assign active_div_last            = active_effective_ratio - DIV_ONE;
assign active_low_cycles          = active_effective_ratio - (active_effective_ratio >> 1);
assign active_low_last            = active_low_cycles - DIV_ONE;
assign active_div_enable_count    = (active_low_cycles > DIV_ONE) ?
                                    (active_low_last - DIV_ONE) : active_div_last;
assign safe_wait_limit  = {2'b00, active_effective_ratio} +
                          {{DIV_WIDTH{1'b0}}, 2'b10};
assign divided_rise_event    = (div_count == active_low_last);
assign divided_fall_event    = (div_count == active_div_last);
assign request_detect_event  = (curr_st == STATE_RUN) &&
                               (request_toggle_sync != request_seen);

// ---------------------------------------------------------------------------------------------------------------------
// State transitions
// ---------------------------------------------------------------------------------------------------------------------
always @(*)
begin : STATE_NEXT_PROC
  next_st               = curr_st;

  case (curr_st)
    STATE_SETTLE:
    begin
      if ((settle_rise_count == 3'd3) && (divided_rise_event == 1'b1))
      begin
        next_st         = STATE_WAIT_PHASE_LOW;
      end
    end
    STATE_WAIT_PHASE_LOW:
    begin
      if (divided_fall_event == 1'b1)
      begin
        next_st         = STATE_PREPARE;
      end
    end
    STATE_PREPARE:
    begin
      next_st           = STATE_FIRST_EDGE;
    end
    STATE_FIRST_EDGE:
    begin
      next_st           = STATE_RUN;
    end
    STATE_RUN:
    begin
      if (request_detect_event == 1'b1)
      begin
        next_st         = STATE_WAIT_OUTPUT_LOW;
      end
    end
    STATE_WAIT_OUTPUT_LOW:
    begin
      if (safe_wait_count == safe_wait_limit)
      begin
        next_st         = STATE_LOAD;
      end
    end
    STATE_LOAD:
    begin
      next_st           = STATE_SETTLE;
    end
    default:
    begin
      next_st           = STATE_SETTLE;
    end
  endcase
end

always @(posedge clk_d or negedge rst_d_n)
begin : STATE_REG_PROC
  if (rst_d_n == 1'b0)
  begin
    curr_st             <= STATE_SETTLE;
  end
  else
  begin
    curr_st             <= next_st;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Request capture and completion acknowledge
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_d or negedge rst_d_n)
begin : REQUEST_SEEN_PROC
  if (rst_d_n == 1'b0)
  begin
    request_seen        <= 1'b0;
  end
  else if (request_detect_event == 1'b1)
  begin
    request_seen        <= request_toggle_sync;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : PENDING_RATIO_PROC
  if (rst_d_n == 1'b0)
  begin
    pending_ratio       <= RESET_DIV[DIV_WIDTH-1:0];
  end
  else if (request_detect_event == 1'b1)
  begin
    pending_ratio       <= request_payload;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : UPDATE_PENDING_PROC
  if (rst_d_n == 1'b0)
  begin
    update_pending      <= 1'b0;
  end
  else if (request_detect_event == 1'b1)
  begin
    update_pending      <= 1'b1;
  end
  else if ((curr_st == STATE_FIRST_EDGE) && (update_pending == 1'b1))
  begin
    update_pending      <= 1'b0;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : REQUEST_ACK_PROC
  if (rst_d_n == 1'b0)
  begin
    request_ack         <= 1'b0;
  end
  else if ((curr_st == STATE_FIRST_EDGE) && (update_pending == 1'b1))
  begin
    request_ack         <= request_seen;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Path settling and safe low-level counting
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_d or negedge rst_d_n)
begin : SETTLE_COUNT_PROC
  if (rst_d_n == 1'b0)
  begin
    settle_rise_count   <= 3'd0;
  end
  else if (curr_st == STATE_LOAD)
  begin
    settle_rise_count   <= 3'd0;
  end
  else if ((curr_st == STATE_SETTLE) && (divided_rise_event == 1'b1) &&
  (settle_rise_count < 3'd4))
  begin
    settle_rise_count   <= settle_rise_count + 1'b1;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : SAFE_WAIT_COUNT_PROC
  if (rst_d_n == 1'b0)
  begin
    safe_wait_count     <= {(DIV_WIDTH+2){1'b0}};
  end
  else if (curr_st != STATE_WAIT_OUTPUT_LOW)
  begin
    safe_wait_count     <= {(DIV_WIDTH+2){1'b0}};
  end
  else if (safe_wait_count < safe_wait_limit)
  begin
    safe_wait_count     <= safe_wait_count + 1'b1;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Active divide ratio, internal divide phase and path selection
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_d or negedge rst_d_n)
begin : ACTIVE_RATIO_PROC
  if (rst_d_n == 1'b0)
  begin
    active_ratio        <= RESET_DIV[DIV_WIDTH-1:0];
  end
  else if (curr_st == STATE_LOAD)
  begin
    active_ratio        <= pending_ratio;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : DIV_COUNT_PROC
  if (rst_d_n == 1'b0)
  begin
    div_count           <= ((RESET_DIV[DIV_WIDTH-1:0] == DIV_ONE) ? DIV_TWO :
    RESET_DIV[DIV_WIDTH-1:0]) - DIV_ONE;
  end
  else if (curr_st == STATE_LOAD)
  begin
    div_count           <= pending_effective_ratio - DIV_ONE;
  end
  else if (curr_st == STATE_PREPARE)
  begin
    div_count           <= active_low_last;
  end
  else if (divided_fall_event == 1'b1)
  begin
    div_count           <= {DIV_WIDTH{1'b0}};
  end
  else
  begin
    div_count           <= div_count + 1'b1;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : DIVIDED_CLOCK_PROC
  if (rst_d_n == 1'b0)
  begin
    divided_clock       <= 1'b0;
  end
  else if ((curr_st == STATE_LOAD) || (curr_st == STATE_PREPARE))
  begin
    divided_clock       <= 1'b0;
  end
  else if (divided_fall_event == 1'b1)
  begin
    divided_clock       <= 1'b0;
  end
  else if (divided_rise_event == 1'b1)
  begin
    divided_clock       <= 1'b1;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : PATH_SELECT_PROC
  if (rst_d_n == 1'b0)
  begin
    select_direct       <= (RESET_DIV[DIV_WIDTH-1:0] == DIV_ONE);
  end
  else if (curr_st == STATE_LOAD)
  begin
    select_direct       <= (pending_ratio == DIV_ONE);
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Final output gating and divide-cycle enable
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk_d or negedge rst_d_n)
begin : OUTPUT_GATE_ENABLE_PROC
  if (rst_d_n == 1'b0)
  begin
    output_gate_enable  <= 1'b0;
  end
  else if (request_detect_event == 1'b1)
  begin
    output_gate_enable  <= 1'b0;
  end
  else if (curr_st == STATE_PREPARE)
  begin
    output_gate_enable  <= 1'b1;
  end
end

always @(posedge clk_d or negedge rst_d_n)
begin : OUT_DIV_ENABLE_PROC
  if (rst_d_n == 1'b0)
  begin
    div_en_d            <= 1'b0;
  end
  else if (request_detect_event == 1'b1)
  begin
    div_en_d            <= 1'b0;
  end
  else
  begin
    case (curr_st)
      STATE_PREPARE:
      begin
        div_en_d        <= 1'b1;
      end
      STATE_FIRST_EDGE:
      begin
        div_en_d        <= (active_ratio == DIV_ONE);
      end
      STATE_RUN:
      begin
        if (active_ratio == DIV_ONE)
        begin
          div_en_d      <= 1'b1;
        end
        else if (div_count == active_div_enable_count)
        begin
          div_en_d      <= 1'b1;
        end
        else
        begin
          div_en_d      <= 1'b0;
        end
      end
      default:
      begin
        div_en_d        <= 1'b0;
      end
    endcase
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Glitch-free path selection and final clock gating
// ---------------------------------------------------------------------------------------------------------------------
CBB_CRG_CLKSW
U_CBB_CRG_CLKSW
(
.clk_s0                                ( divided_clock                         ),
.clk_s1                                ( clk_d                                 ),
.sel                                   ( select_direct                         ),
.rst_s0_n                              ( rst_d_n                               ),
.rst_s1_n                              ( rst_d_n                               ),
.clk_out                               ( switched_clock                        )
);

CBB_CRG_CLKGT
U_CBB_CRG_CLKGT
(
.clk                                   ( switched_clock                        ),
.clk_en                                ( output_gate_enable                    ),
.test                                  ( 1'b0                                  ),
.clk_out                               ( clk_out                               )
);

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_CRG_DCD_ASSERT_ON
    `include "cbb_crg_dcd_assert.sv"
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
