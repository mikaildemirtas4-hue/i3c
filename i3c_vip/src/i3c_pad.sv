//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_pad.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Connects one i3c_if to inout pads, for a design that
//                exposes SCL and SDA as inout. Needs a simulator with
//                strength resolution. Instantiate one i3c_pad per attachment
//                and one pullup per line.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

`ifndef I3C_PAD_SV
`define I3C_PAD_SV
module i3c_pad (
    i3c_if bus_if,
    inout wire scl,
    inout wire sda
);
  timeunit 1ns; timeprecision 1ps;
  assign scl = bus_if.scl_oe ? bus_if.scl_o : 1'bz;
  assign sda = bus_if.sda_oe ? bus_if.sda_o : 1'bz;
  assign bus_if.scl_i = scl;
  assign bus_if.sda_i = sda;
  // A push-pull clash resolves to X on a strength simulator
  assign bus_if.contention_i = ((^scl) === 1'bx) || ((^sda) === 1'bx);
endmodule
`endif
