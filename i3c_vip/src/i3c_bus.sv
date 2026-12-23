//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_bus.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Resolves N attachments onto one SCL and SDA pair.
//                A device that drives 0 wins. A released line returns to 1
//                after PULLUP_RISE. A push-pull clash that lasts longer than
//                CONTENTION_FILTER is reported.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

`ifndef I3C_BUS_SV
`define I3C_BUS_SV
module i3c_bus #(
    parameter int      N                 = 2,
    parameter realtime PULLUP_RISE       = 0ns,
    parameter realtime CONTENTION_FILTER = 2ns
) (
    input  logic [N-1:0] scl_o,
    input  logic [N-1:0] scl_oe,
    input  logic [N-1:0] sda_o,
    input  logic [N-1:0] sda_oe,
    output logic         scl,
    output logic         sda,
    output logic         contention
);
  timeunit 1ns; timeprecision 1ps;

  logic scl_clash, sda_clash;

  i3c_line #(
      .N(N),
      .RISE(PULLUP_RISE),
      .FILTER(CONTENTION_FILTER)
  ) u_scl (
      .o(scl_o),
      .oe(scl_oe),
      .line(scl),
      .clash(scl_clash)
  );
  i3c_line #(
      .N(N),
      .RISE(PULLUP_RISE),
      .FILTER(CONTENTION_FILTER)
  ) u_sda (
      .o(sda_o),
      .oe(sda_oe),
      .line(sda),
      .clash(sda_clash)
  );

  assign contention = scl_clash | sda_clash;
endmodule

module i3c_line #(
    parameter int      N      = 2,
    parameter realtime RISE   = 0ns,
    parameter realtime FILTER = 2ns
) (
    input  logic [N-1:0] o,
    input  logic [N-1:0] oe,
    output logic         line,
    output logic         clash
);
  timeunit 1ns; timeprecision 1ps;

  logic low, high, pulled, both;
  int unsigned stamp_r = 0, stamp_c = 0;

  assign low  = |(oe & ~o);
  assign high = |(oe & o);
  assign both = low & high;

  initial begin
    pulled = 1'b1;
    clash  = 1'b0;
  end

  assign line = low ? 1'b0 : (high ? 1'b1 : pulled);

  always @(low, high) begin
    stamp_r++;
    if (low) pulled = 1'b0;
    else if (high) pulled = 1'b1;
    else if (RISE <= 0.0) pulled = 1'b1;
    else begin
      automatic int unsigned s = stamp_r;
      fork
        begin
          #(RISE);
          if (s == stamp_r) pulled = 1'b1;
        end
      join_none
    end
  end

  always @(both) begin
    stamp_c++;
    if (!both) clash = 1'b0;
    else begin
      automatic int unsigned s = stamp_c;
      fork
        begin
          #(FILTER);
          if (s == stamp_c) clash = 1'b1;
        end
      join_none
    end
  end
endmodule
`endif
