//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_selftest_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Top level of the self-test: one VIP controller, four VIP
//                targets and one monitor on one bus.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module i3c_selftest_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import i3c_test_pkg::*;

  localparam int NT = 4;
  localparam int N = NT + 1;

  i3c_if ctl_if ();
  i3c_if tgt_if[NT] ();
  i3c_if mon_if ();

  logic [N-1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;
  logic rst_n = 1'b1;

  i3c_bus #(
      .N(N),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  assign scl_o[0] = ctl_if.scl_o;
  assign scl_oe[0] = ctl_if.scl_oe;
  assign sda_o[0] = ctl_if.sda_o;
  assign sda_oe[0] = ctl_if.sda_oe;
  assign ctl_if.scl_i = scl;
  assign ctl_if.sda_i = sda;
  assign ctl_if.contention_i = contention;
  assign ctl_if.rst_n = 1'b1;
  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = inject_unknown ? 1'bx : sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  for (genvar g = 0; g < NT; g++) begin : g_tgt
    assign scl_o[g+1] = tgt_if[g].scl_o;
    assign scl_oe[g+1] = tgt_if[g].scl_oe;
    assign sda_o[g+1] = tgt_if[g].sda_o;
    assign sda_oe[g+1] = tgt_if[g].sda_oe;
    assign tgt_if[g].scl_i = scl;
    assign tgt_if[g].sda_i = sda;
    assign tgt_if[g].contention_i = contention;
    assign tgt_if[g].rst_n = rst_n;
    initial uvm_config_db#(virtual i3c_if)::set(null, "*", $sformatf("tgt_vif%0d", g), tgt_if[g]);
  end

  // Tests pulse the target reset through this event pair
  initial
    forever begin
      wait (reset_request);
      rst_n = 1'b0;
      #100ns;
      rst_n = 1'b1;
      reset_request = 0;
    end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    if ($test$plusargs("WAVES")) begin
      $dumpfile("waves.vcd");
      $dumpvars(0, i3c_selftest_top);
    end
    run_test();
  end
endmodule
