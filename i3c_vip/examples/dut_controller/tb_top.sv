//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : tb_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Example bench: a controller design, one VIP target and the
//                monitor.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

`include "uvm_macros.svh"
module tb_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import my_test_pkg::*;

  i3c_if tgt_if ();
  i3c_if mon_if ();

  logic [1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention, rst_n;
  logic done;
  logic [7:0] rdata;

  i3c_bus #(
      .N(2),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  // Attachment 0: device under test
  my_i3c_controller dut (
      .rst_n (rst_n),
      .scl_i (scl),
      .sda_i (sda),
      .scl_o (scl_o[0]),
      .scl_oe(scl_oe[0]),
      .sda_o (sda_o[0]),
      .sda_oe(sda_oe[0]),
      .done  (done),
      .rdata (rdata)
  );

  // Attachment 1: VIP target
  assign scl_o[1] = tgt_if.scl_o;
  assign scl_oe[1] = tgt_if.scl_oe;
  assign sda_o[1] = tgt_if.sda_o;
  assign sda_oe[1] = tgt_if.sda_oe;
  assign tgt_if.scl_i = scl;
  assign tgt_if.sda_i = sda;
  assign tgt_if.contention_i = contention;
  assign tgt_if.rst_n = rst_n;

  // Monitor: listens only
  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = rst_n;

  initial begin
    rst_n = 1'b0;
    #100ns rst_n = 1'b1;
  end

  // Tells the test that the design has finished
  always @(posedge done) begin
    if (rdata !== 8'hA5) `uvm_error("TB", $sformatf("DUT read %02h", rdata))
    uvm_event_pool::get_global("dut_done").trigger();
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "tgt_vif", tgt_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    run_test("my_controller_test");
  end
endmodule
