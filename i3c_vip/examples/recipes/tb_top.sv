//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : tb_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Bench of the code recipes: one VIP controller and two VIP
//                targets.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module tb_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import my_test_pkg::*;

  localparam int NT = 2;
  i3c_if ctl_if ();
  i3c_if mon_if ();
  i3c_if tgt_if[NT] ();

  logic [NT:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;

  i3c_bus #(
      .N(NT + 1),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  assign scl_o[NT] = ctl_if.scl_o;
  assign scl_oe[NT] = ctl_if.scl_oe;
  assign sda_o[NT] = ctl_if.sda_o;
  assign sda_oe[NT] = ctl_if.sda_oe;
  assign ctl_if.scl_i = scl;
  assign ctl_if.sda_i = sda;
  assign ctl_if.contention_i = contention;
  assign ctl_if.rst_n = 1'b1;

  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  for (genvar g = 0; g < NT; g++) begin : g_tgt
    assign scl_o[g] = tgt_if[g].scl_o;
    assign scl_oe[g] = tgt_if[g].scl_oe;
    assign sda_o[g] = tgt_if[g].sda_o;
    assign sda_oe[g] = tgt_if[g].sda_oe;
    assign tgt_if[g].scl_i = scl;
    assign tgt_if[g].sda_i = sda;
    assign tgt_if[g].contention_i = contention;
    assign tgt_if[g].rst_n = 1'b1;
    initial uvm_config_db#(virtual i3c_if)::set(null, "*", $sformatf("tgt_vif%0d", g), tgt_if[g]);
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    run_test("my_recipes_test");
  end
endmodule
