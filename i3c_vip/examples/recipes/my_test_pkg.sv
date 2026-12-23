//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : my_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : The code recipes of the User Guide, one task each.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package my_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  // Returns its own byte number and ends every read after 8 bytes
  class my_app extends i3c_target_app;
    `uvm_object_utils(my_app)
    function new(string name = "my_app");
      super.new(name);
    endfunction
    virtual function void read_byte(int unsigned idx, output bit [7:0] d, output bit last);
      d    = 8'(idx);
      last = (idx == 7);
    endfunction
  endclass

  class my_reg extends uvm_reg;
    `uvm_object_utils(my_reg)
    uvm_reg_field f;
    function new(string name = "my_reg");
      super.new(name, 8, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      f = uvm_reg_field::type_id::create("f");
      f.configure(this, 8, 0, "RW", 0, 8'h00, 1, 1, 1);
    endfunction
  endclass

  class my_block extends uvm_reg_block;
    `uvm_object_utils(my_block)
    my_reg r;
    function new(string name = "my_block");
      super.new(name, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      default_map = create_map("map", 0, 1, UVM_LITTLE_ENDIAN);
      r = my_reg::type_id::create("r");
      r.configure(this);
      r.build();
      default_map.add_reg(r, 'h80, "RW");
      lock_model();
    endfunction
  endclass

  class my_recipes_test extends uvm_test;
    `uvm_component_utils(my_recipes_test)
    i3c_env                 env;
    i3c_env_cfg             cfg;
    i3c_controller_base_seq c;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      cfg = i3c_env_cfg::type_id::create("cfg");
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "ctl_vif", cfg.ctl.vif))
        `uvm_fatal("TB", "ctl_vif missing")
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
        `uvm_fatal("TB", "mon_vif missing")
      for (int i = 0; i < 2; i++) begin
        virtual i3c_if v;
        i3c_device_cfg d = i3c_device_cfg::type_id::create($sformatf("d%0d", i));
        if (!uvm_config_db#(virtual i3c_if)::get(this, "", $sformatf("tgt_vif%0d", i), v))
          `uvm_fatal("TB", "tgt_vif missing")
        d.pid = 48'h0123_4567_0000 + 48'(i);
        d.bcr = 8'h06;
        if (i == 0) begin
          d.has_static_addr = 1;
          d.static_addr     = 7'h50;
        end
        void'(cfg.add_target(v, d));
      end
      uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
      // Target 1 uses my_app instead of the default register file
      i3c_target_app::type_id::set_inst_override(my_app::get_type(), "env.tgt1.drv.app", this);
      env = i3c_env::type_id::create("env", this);
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      c = i3c_controller_base_seq::type_id::create("c");
      c.set_sequencer(env.ctl.sqr);
      #1us;
      assign_addresses();
      several_targets();
      cccs();
      static_to_dynamic();
      in_band_interrupt();
      own_application();
      expected_error();
      registers();
      reset_pattern();
      speed();
      #1us;
      phase.drop_objection(this);
    endtask

    function void need(bit ok, string what);
      if (!ok) `uvm_error("TEST", what)
    endfunction

    task assign_addresses();
      void'(c.make(I3C_OP_ENTDAA));
      c.it.daa_addrs.push_back(7'h10);
      c.it.daa_addrs.push_back(7'h11);
      c.send();
      need(c.it.daa_found.size() == 2, "ENTDAA");
    endtask

    task several_targets();
      i3c_byte_q wdata;
      wdata.push_back(8'h20);
      wdata.push_back(8'h77);
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(7'h10, wdata));
      c.it.segs.push_back(i3c_seg::rd(7'h11, 4));
      c.send();
      need(c.it.status == I3C_ST_OK && c.it.segs[1].data.size() == 4, "several targets");
    endtask

    task cccs();
      i3c_byte_q d;
      d.push_back(8'h00);
      d.push_back(8'h40);
      c.ccc_broadcast(CCC_SETMWL_B, d);
      c.ccc_get(CCC_GETMWL, 7'h10, 2, d);
      need(d.size() == 2 && d[1] == 8'h40, "SETMWL");
      // Direct CCC with a defining byte, for two targets: time of a peripheral reset
      void'(c.make(I3C_OP_CCC_DIRECT));
      c.it.ccc      = CCC_RSTACT_D;
      c.it.has_def  = 1;
      c.it.def_byte = 8'h81;
      c.it.segs.push_back(i3c_seg::rd(7'h10, 1));
      c.it.segs.push_back(i3c_seg::rd(7'h11, 1));
      c.send();
      need(c.it.status == I3C_ST_OK, "RSTACT read");
    endtask

    task static_to_dynamic();
      i3c_byte_q d;
      c.ccc_broadcast(CCC_RSTDAA_B);
      d.push_back({7'h30, 1'b0});  // new address in bits 7:1
      c.ccc_set(CCC_SETDASA, 7'h50, d);  // static address 7'h50 becomes 7'h30
      need(env.tgt[0].drv.st.da == 7'h30, "SETDASA");
      c.ccc_broadcast(CCC_RSTDAA_B);
      assign_addresses();
    endtask

    task in_band_interrupt();
      i3c_target_request_seq r = i3c_target_request_seq::type_id::create("r");
      r.kind = I3C_REQ_IBI;  // or I3C_REQ_HOT_JOIN
      r.payload.push_back(8'hA0);  // mandatory data byte first
      r.start(env.tgt[0].sqr);
      if (!r.req_item.acked) `uvm_error("TEST", "IBI not accepted")
    endtask

    task own_application();
      i3c_byte_q d;
      c.priv_read(7'h11, 20, d);
      need(d.size() == 8 && d[7] == 8'h07 && c.it.segs[0].target_ended, "own application");
    endtask

    task expected_error();
      i3c_byte_q d;
      repeat (4) d.push_back(8'h55);
      env.chk.expect_violation(I3C_FRM_WR_PARITY, 1);
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(7'h10, d));
      c.it.segs[0].err_parity_idx = 2;
      c.send();
      need(env.tgt[0].drv.st.te_count[2] == 1, "TE2 not detected");
    endtask

    task registers();
      uvm_status_e    status;
      uvm_reg_data_t  value;
      my_block        regmodel = my_block::type_id::create("regmodel");
      i3c_reg_adapter ad = i3c_reg_adapter::type_id::create("ad");
      regmodel.build();
      ad.addr = 7'h10;  // dynamic address, before the first access
      regmodel.default_map.set_sequencer(env.ctl.sqr, ad);
      regmodel.default_map.set_auto_predict(1);
      regmodel.r.write(status, 8'h3C);
      regmodel.r.read(status, value);
      need(status == UVM_IS_OK && value == 8'h3C, "register access");
    endtask

    task reset_pattern();
      i3c_byte_q events;
      events.push_back(8'h01);
      c.ccc_broadcast(CCC_DISEC_B, events);  // no IBI allowed from here on
      c.target_reset(8'h02);  // RSTACT whole target, then the pattern
      need(env.tgt[0].drv.st.chip_resets == 1, "target reset");
      assign_addresses();  // the addresses are gone
      in_band_interrupt();  // and so is DISEC
    endtask

    task speed();
      i3c_byte_q d;
      cfg.ctl.timing.set_sdr_mhz(10.0);
      cfg.ctl.timing.set_i2c_speed(I3C_I2C_FMP);
      cfg.limits.set_i2c_speed(I3C_I2C_FMP);
      foreach (cfg.tgt[i]) cfg.tgt[i].timing.set_i2c_speed(I3C_I2C_FMP);
      c.priv_read(7'h10, 4, d);
      need(d.size() == 4, "read at 10 MHz");
    endtask
  endclass
endpackage
