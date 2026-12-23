//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : my_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Example test: a controller design against a VIP target.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package my_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  class my_controller_test extends uvm_test;
    `uvm_component_utils(my_controller_test)
    i3c_env     env;
    i3c_env_cfg cfg;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      virtual i3c_if v;
      i3c_device_cfg d;
      super.build_phase(phase);
      cfg                = i3c_env_cfg::type_id::create("cfg");
      cfg.has_controller = 0;  // the DUT is the controller
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "tgt_vif", v))
        `uvm_fatal("TB", "tgt_vif missing")
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
        `uvm_fatal("TB", "mon_vif missing")
      d              = i3c_device_cfg::type_id::create("d");
      d.pid          = 48'h0123_4567_89AB;
      d.bcr          = 8'h06;  // IBI with mandatory data byte
      d.check_memory = 1;
      void'(cfg.add_target(v, d));
      uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
      env = i3c_env::type_id::create("env", this);
    endfunction

    virtual task run_phase(uvm_phase phase);
      uvm_event done = uvm_event_pool::get_global("dut_done");
      phase.raise_objection(this);
      fork
        begin
          fork
            done.wait_on();
            begin
              #1ms;
              `uvm_error("TEST", "DUT did not finish")
            end
          join_any
          disable fork;
        end
      join
      if (!env.tgt[0].drv.st.da_valid) `uvm_error("TEST", "No address assigned")
      if (env.tgt[0].drv.app.mem[8'h10] != 8'hA5) `uvm_error("TEST", "Register not written")
      #1us;
      phase.drop_objection(this);
    endtask
  endclass
endpackage
