//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_pad_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Self-test bench with inout pads: the agents connect through
//                i3c_pad to a bus with pull-up resistors. Needs a simulator
//                with strength resolution.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module i3c_pad_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import i3c_test_pkg::*;

  localparam int NT = 4;

  i3c_if ctl_if ();
  i3c_if tgt_if[NT] ();
  i3c_if mon_if ();

  wire scl, sda;
  logic rst_n = 1'b1;

  pullup (scl);
  pullup (sda);

  i3c_pad u_ctl_pad (
      .bus_if(ctl_if),
      .scl(scl),
      .sda(sda)
  );
  i3c_pad u_mon_pad (
      .bus_if(mon_if),
      .scl(scl),
      .sda(sda)
  );
  assign ctl_if.rst_n = 1'b1;
  assign mon_if.rst_n = 1'b1;

  for (genvar g = 0; g < NT; g++) begin : g_tgt
    i3c_pad u_pad (
        .bus_if(tgt_if[g]),
        .scl(scl),
        .sda(sda)
    );
    assign tgt_if[g].rst_n = rst_n;
    initial uvm_config_db#(virtual i3c_if)::set(null, "*", $sformatf("tgt_vif%0d", g), tgt_if[g]);
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    run_test();
  end
endmodule
