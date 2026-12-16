// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Pure combinational SIMD integer add/subtract: lane-independent, runtime signedness, static saturation config.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADDSUB_LANE_V
`define CBB_SIMD_INT_ADDSUB_LANE_V

module CBB_SIMD_INT_ADDSUB_LANE
  #(
   parameter integer INPUT_WIDTH                 = 8,                          // Total lane width: 4, 8, 16, 32
   parameter integer SAT_MODE                    = 0                           // 0: truncation; 1: saturation
   )
   (
   input wire      [INPUT_WIDTH-1:0]             a,
   input wire      [INPUT_WIDTH-1:0]             b,
   input wire                                    tc_mode,                      // 0: unsigned; 1: two's-complement signed
   output wire     [INPUT_WIDTH-1:0]             z_add,                        // Per-lane addition result; handling decided by SAT_MODE and tc_mode
   output wire     [INPUT_WIDTH-1:0]             z_sub                         // Per-lane a-b result; handling decided by SAT_MODE and tc_mode
   );

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
localparam integer LEVELS                        = $clog2(INPUT_WIDTH);
localparam integer SAT_ACTIVE                    = (SAT_MODE == 1) ? 1 : 0;
localparam integer CARRY_WIDTH                   = INPUT_WIDTH - 1 + SAT_ACTIVE;
localparam integer G_COUNT                       = 2*INPUT_WIDTH - 2 - LEVELS + SAT_ACTIVE*(LEVELS+1);
localparam integer P_COUNT                       = G_COUNT - LEVELS - SAT_ACTIVE;
// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
wire               [INPUT_WIDTH-1:0]             shared_p;
wire               [G_COUNT-1:0]                 add_g;
wire               [P_COUNT-1:0]                 add_p;
wire               [CARRY_WIDTH:0]               add_carry;
wire               [INPUT_WIDTH-1:0]             raw_add;
wire               [G_COUNT-1:0]                 sub_g;
wire               [P_COUNT-1:0]                 sub_p;
wire               [CARRY_WIDTH:0]               sub_carry;
wire               [INPUT_WIDTH-1:0]             raw_sub;
genvar                                           level_idx;
genvar                                           node_idx;
genvar                                           bit_idx;

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
assign shared_p[INPUT_WIDTH-1:0]  = a[INPUT_WIDTH-1:0] ^ b[INPUT_WIDTH-1:0];
assign add_carry[0]               = 1'b0;
assign sub_carry[0]               = 1'b1;

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (level_idx = 0; level_idx < LEVELS+SAT_ACTIVE; level_idx = level_idx + 1)
  begin : UP_LOOP
    localparam integer BASE                      = 2*INPUT_WIDTH - 2*(INPUT_WIDTH >> level_idx)
                                                   - (1-SAT_ACTIVE)*level_idx;
    for (node_idx = 0; node_idx < (CARRY_WIDTH >> level_idx); node_idx = node_idx + 1)
    begin : NODE_LOOP
      if (level_idx == 0)
      begin : BIT_BRANCH
        if (node_idx == 0)
        begin : CIN_BRANCH
          assign add_g[BASE+node_idx]  = a[0] & b[0];
          assign sub_g[BASE+node_idx]  = a[0] | ~b[0];
        end
        else
        begin : GEN_BRANCH
          assign add_p[BASE-level_idx+node_idx-1]     = shared_p[node_idx];
          assign add_g[BASE+node_idx]                 = a[node_idx] & b[node_idx];
          assign sub_p[BASE-level_idx+node_idx-1]     = ~shared_p[node_idx];
          assign sub_g[BASE+node_idx]                 = a[node_idx] & ~b[node_idx];
        end
      end
      else
      begin : GROUP_BRANCH
        localparam integer PREV                  = 2*INPUT_WIDTH - 2*(INPUT_WIDTH >> (level_idx-1))
                                                   - (1-SAT_ACTIVE)*(level_idx-1);
        assign add_g[BASE+node_idx]    = add_g[PREV+2*node_idx+1] | (add_p[PREV-level_idx+2*node_idx+1]
                                         & add_g[PREV+2*node_idx]);
        assign sub_g[BASE+node_idx]    = sub_g[PREV+2*node_idx+1] | (sub_p[PREV-level_idx+2*node_idx+1]
                                         & sub_g[PREV+2*node_idx]);
        if (node_idx > 0)
        begin : PROP_BRANCH
          assign add_p[BASE-level_idx+node_idx-1]     = add_p[PREV-level_idx+2*node_idx+1]
                                                        & add_p[PREV-level_idx+2*node_idx];
          assign sub_p[BASE-level_idx+node_idx-1]     = sub_p[PREV-level_idx+2*node_idx+1]
                                                        & sub_p[PREV-level_idx+2*node_idx];
        end
      end
    end
  end

  for (bit_idx = 1; bit_idx <= CARRY_WIDTH; bit_idx = bit_idx + 1)
  begin : DOWN_LOOP
    localparam integer SPAN                      = bit_idx & (-bit_idx);
    localparam integer LEVEL                     = $clog2(SPAN);
    localparam integer NODE                      = (bit_idx / SPAN) - 1;
    localparam integer BASE                      = 2*INPUT_WIDTH - 2*(INPUT_WIDTH >> LEVEL) - (1-SAT_ACTIVE)*LEVEL;
    if (bit_idx == SPAN)
    begin : PREFIX_BRANCH
      assign add_carry[bit_idx]   = add_g[BASE+NODE];
      assign sub_carry[bit_idx]   = sub_g[BASE+NODE];
    end
    else
    begin : MERGE_BRANCH
      assign add_carry[bit_idx]   = add_g[BASE+NODE] | (add_p[BASE-LEVEL+NODE-1] & add_carry[bit_idx-SPAN]);
      assign sub_carry[bit_idx]   = sub_g[BASE+NODE] | (sub_p[BASE-LEVEL+NODE-1] & sub_carry[bit_idx-SPAN]);
    end
  end
endgenerate

assign raw_add[INPUT_WIDTH-1:0]   = shared_p[INPUT_WIDTH-1:0] ^ add_carry[INPUT_WIDTH-1:0];
assign raw_sub[INPUT_WIDTH-1:0]   = ~shared_p[INPUT_WIDTH-1:0] ^ sub_carry[INPUT_WIDTH-1:0];

// ---------------------------------------------------------------------------------------------------------------------
// ---------------------------------------------------------------------------------------------------------------------
generate
  if (SAT_MODE == 0)
  begin : TRUNCATION_BRANCH
    assign z_add[INPUT_WIDTH-1:0] = raw_add[INPUT_WIDTH-1:0];
    assign z_sub[INPUT_WIDTH-1:0] = raw_sub[INPUT_WIDTH-1:0];
  end
  else
  begin : SATURATION_BRANCH
    wire           [INPUT_WIDTH-1:0]             signed_limit;
    wire                                         add_overflow;
    wire                                         add_clip;
    wire           [INPUT_WIDTH-1:0]             add_limit;
    wire                                         sub_overflow;
    wire                                         sub_clip;
    wire           [INPUT_WIDTH-1:0]             sub_limit;

    assign signed_limit[INPUT_WIDTH-1:0]    = {a[INPUT_WIDTH-1], {(INPUT_WIDTH-1){~a[INPUT_WIDTH-1]}}};
    assign add_overflow                     = ~shared_p[INPUT_WIDTH-1] & (raw_add[INPUT_WIDTH-1] ^ a[INPUT_WIDTH-1]);
    assign add_clip                         = (tc_mode == 1'b1) ? add_overflow : add_carry[INPUT_WIDTH];
    assign add_limit[INPUT_WIDTH-1:0]       = (tc_mode == 1'b1) ? signed_limit[INPUT_WIDTH-1:0] : {INPUT_WIDTH{1'b1}};
    assign z_add[INPUT_WIDTH-1:0]           = (add_clip == 1'b1) ? add_limit[INPUT_WIDTH-1:0]
                                              : raw_add[INPUT_WIDTH-1:0];
    assign sub_overflow                     = shared_p[INPUT_WIDTH-1] & (raw_sub[INPUT_WIDTH-1] ^ a[INPUT_WIDTH-1]);
    assign sub_clip                         = (tc_mode == 1'b1) ? sub_overflow : ~sub_carry[INPUT_WIDTH];
    assign sub_limit[INPUT_WIDTH-1:0]       = (tc_mode == 1'b1) ? signed_limit[INPUT_WIDTH-1:0] : {INPUT_WIDTH{1'b0}};
    assign z_sub[INPUT_WIDTH-1:0]           = (sub_clip == 1'b1) ? sub_limit[INPUT_WIDTH-1:0]
                                              : raw_sub[INPUT_WIDTH-1:0];
  end
endgenerate

endmodule
`endif
// =====================================================================================================================