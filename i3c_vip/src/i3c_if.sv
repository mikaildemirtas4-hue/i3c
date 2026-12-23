//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_if.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : One attachment point on an I3C bus. Every agent and every
//                design under test owns one instance.
//                Outputs are value and enable pairs, never inout, so that
//                the VIP runs on simulators with and without strength
//                support. i3c_bus resolves all attachments. i3c_pad converts
//                an attachment to a pair of inout pads.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

`ifndef I3C_IF_SV
`define I3C_IF_SV
interface i3c_if;
  timeunit 1ns; timeprecision 1ps;

  // Resolved bus level, driven by i3c_bus (or i3c_pad)
  logic scl_i;
  logic sda_i;
  logic contention_i;  // high while two devices push opposite SDA/SCL levels

  // Drive request of this attachment
  logic scl_o;
  logic scl_oe;
  logic sda_o;
  logic sda_oe;

  // Asynchronous reset of the attached model, active low (tie high if unused)
  logic rst_n;

  initial begin
    scl_o  = 1'b1;
    scl_oe = 1'b0;
    sda_o  = 1'b1;
    sda_oe = 1'b0;
  end

  // Drive helpers used by the BFMs ------------------------------------------
  function automatic void sda_drive(bit v);  // push-pull
    sda_o  = v;
    sda_oe = 1'b1;
  endfunction

  function automatic void sda_open_drain(bit v);  // open-drain
    sda_o  = 1'b0;
    sda_oe = ~v;
  endfunction

  function automatic void sda_release();
    sda_oe = 1'b0;
  endfunction

  function automatic void scl_drive(bit v);
    scl_o  = v;
    scl_oe = 1'b1;
  endfunction

  function automatic void scl_open_drain(bit v);
    scl_o  = 1'b0;
    scl_oe = ~v;
  endfunction

  function automatic void scl_release();
    scl_oe = 1'b0;
  endfunction
endinterface
`endif
