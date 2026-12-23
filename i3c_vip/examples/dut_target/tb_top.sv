//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : tb_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Example bench: a target design, the VIP controller and the
//                monitor.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module tb_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import my_test_pkg::*;

  i3c_if ctl_if ();
  i3c_if mon_if ();

  logic [1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;

  i3c_bus #(
      .N(2),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  // Attachment 0: VIP controller
  assign scl_o[0] = ctl_if.scl_o;
  assign scl_oe[0] = ctl_if.scl_oe;
  assign sda_o[0] = ctl_if.sda_o;
  assign sda_oe[0] = ctl_if.sda_oe;
  assign ctl_if.scl_i = scl;
  assign ctl_if.sda_i = sda;
  assign ctl_if.contention_i = contention;
  assign ctl_if.rst_n = 1'b1;

  // Attachment 1: device under test, never drives SCL
  assign scl_o[1] = 1'b1;
  assign scl_oe[1] = 1'b0;
  my_i3c_target dut (
      .scl_i (scl),
      .sda_i (sda),
      .sda_o (sda_o[1]),
      .sda_oe(sda_oe[1])
  );

  // Monitor: listens only
  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    run_test("my_target_test");
  end
endmodule
