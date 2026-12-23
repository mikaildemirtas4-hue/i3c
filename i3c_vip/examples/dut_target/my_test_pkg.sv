//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : my_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Example test: a target design against the VIP controller.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package my_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  class my_target_test extends uvm_test;
    `uvm_component_utils(my_target_test)
    i3c_env     env;
    i3c_env_cfg cfg;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      i3c_device_cfg dut;
      super.build_phase(phase);
      cfg = i3c_env_cfg::type_id::create("cfg");
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "ctl_vif", cfg.ctl.vif))
        `uvm_fatal("TB", "ctl_vif missing")
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
        `uvm_fatal("TB", "mon_vif missing")
      // What the scoreboard and the checker shall expect from the design
      dut              = i3c_device_cfg::type_id::create("dut");
      dut.pid          = 48'h0123_4567_89AB;
      dut.bcr          = 8'h06;
      dut.dcr          = 8'h00;
      dut.check_memory = 1;  // plain registers, 1 offset byte
      cfg.add_dut(dut);
      uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
      env = i3c_env::type_id::create("env", this);
    endfunction

    virtual task run_phase(uvm_phase phase);
      i3c_controller_base_seq c = i3c_controller_base_seq::type_id::create("c");
      i3c_byte_q offset, d;
      bit [6:0] da;
      phase.raise_objection(this);
      c.set_sequencer(env.ctl.sqr);
      #1us;
      c.entdaa();
      if (c.it.daa_found.size() != 1) `uvm_fatal("TEST", "DUT did not take an address")
      da = c.it.daa_found[0].da;
      d.push_back(8'h10);  // register offset
      d.push_back(8'hA5);  // data
      c.priv_write(da, d);
      offset.push_back(8'h10);
      c.reg_read(da, offset, 1, d);
      if (d.size() != 1 || d[0] != 8'hA5) `uvm_error("TEST", "Read back failed")
      #1us;
      phase.drop_objection(this);
    endtask
  endclass
endpackage
