// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-15
// Description  : CBB_SIMD_INT_PACK_LANE - Single-lane signed integer rounding and saturating narrowing.
//                The input is arithmetically right-shifted by SRC_WIDTH/2 bits.
//                The discarded lower half determines rounding according to vxrm_i.
//                The rounded result is saturated to the signed DST_WIDTH range.
//                Pure combinational logic without clock, reset, handshake, reg, always or initial.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_PACK_LANE_V
`define CBB_SIMD_INT_PACK_LANE_V
module CBB_SIMD_INT_PACK_LANE
   #(
    parameter SRC_WIDTH                              = 16,
    parameter DST_WIDTH                              = 8
    )
    (
    input  wire    [SRC_WIDTH-1:0]                   data_i,
    input  wire    [1:0]                             vxrm_i,
    output wire    [DST_WIDTH-1:0]                   z_o,
    output wire                                      sat_o
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam RND_RNU                                   = 2'b00;
localparam RND_RNE                                   = 2'b01;
localparam RND_RDN                                   = 2'b10;
localparam RND_ROD                                   = 2'b11;

localparam FIXED_SHIFT                               = SRC_WIDTH / 2;

localparam [DST_WIDTH-1:0] SIGNED_MAX                =
    {1'b0, {(DST_WIDTH-1){1'b1}}};

localparam [DST_WIDTH-1:0] SIGNED_MIN                =
    {1'b1, {(DST_WIDTH-1){1'b0}}};

localparam [SRC_WIDTH:0] SIGNED_MAX_EXT              =
    {{(SRC_WIDTH+1-DST_WIDTH){1'b0}}, SIGNED_MAX};

localparam [SRC_WIDTH:0] SIGNED_MIN_EXT              =
    {{(SRC_WIDTH+1-DST_WIDTH){1'b1}}, SIGNED_MIN};

localparam [SRC_WIDTH-1:0] STICKY_MASK               =
    {SRC_WIDTH{1'b1}} >> (SRC_WIDTH-FIXED_SHIFT+1);

// ---------------------------------------------------------------------------------------------------------------------
// Fixed Arithmetic Right Shift
// ---------------------------------------------------------------------------------------------------------------------
wire signed [SRC_WIDTH-1:0] shifted_data;

assign shifted_data =
    $signed(data_i) >>> FIXED_SHIFT;

// ---------------------------------------------------------------------------------------------------------------------
// Rounding Information
// ---------------------------------------------------------------------------------------------------------------------
wire guard_bit;
wire sticky_bit;
wire discarded_nonzero;
wire round_increment;

assign guard_bit =
    data_i[FIXED_SHIFT-1];

assign sticky_bit =
    |(data_i & STICKY_MASK);

assign discarded_nonzero =
    guard_bit | sticky_bit;

assign round_increment =
    (vxrm_i == RND_RNU) ? guard_bit :
    (vxrm_i == RND_RNE) ? (guard_bit &
                           (sticky_bit | shifted_data[0])) :
    (vxrm_i == RND_RDN) ? 1'b0 :
    (vxrm_i == RND_ROD) ? ((~shifted_data[0]) &
                           discarded_nonzero) :
                          1'b0;

// ---------------------------------------------------------------------------------------------------------------------
// Full-Width Rounded Result
// ---------------------------------------------------------------------------------------------------------------------
wire signed [SRC_WIDTH:0] shifted_ext;
wire signed [SRC_WIDTH:0] increment_ext;
wire signed [SRC_WIDTH:0] rounded_data;

assign shifted_ext =
    {shifted_data[SRC_WIDTH-1], shifted_data};

assign increment_ext =
    {{SRC_WIDTH{1'b0}}, round_increment};

assign rounded_data =
    shifted_ext + increment_ext;

// ---------------------------------------------------------------------------------------------------------------------
// Signed Saturation Detection
// ---------------------------------------------------------------------------------------------------------------------
wire positive_overflow;
wire negative_overflow;

assign positive_overflow =
    $signed(rounded_data) > $signed(SIGNED_MAX_EXT);

assign negative_overflow =
    $signed(rounded_data) < $signed(SIGNED_MIN_EXT);

assign sat_o =
    positive_overflow | negative_overflow;

// ---------------------------------------------------------------------------------------------------------------------
// Saturated Output
// ---------------------------------------------------------------------------------------------------------------------
assign z_o =
    positive_overflow ? SIGNED_MAX :
    negative_overflow ? SIGNED_MIN :
                        rounded_data[DST_WIDTH-1:0];

endmodule

`endif // CBB_SIMD_INT_PACK_LANE_V

// =====================================================================================================================
// Modified history
// 2026-09-15  V1.0  Pure combinational fixed-half-shift, rounding and signed saturating narrowing.
// =====================================================================================================================