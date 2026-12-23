//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : vhdl_tgt_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of the VHDL target of the I3C Controller and Target.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package vhdl_tgt_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  class vhdl_tgt_seq extends i3c_controller_base_seq;
    `uvm_object_utils(vhdl_tgt_seq)
    function new(string name = "vhdl_tgt_seq");
      super.new(name);
    endfunction
  endclass

  class vhdl_tgt_base_test extends uvm_test;
    localparam bit [6:0] SA = 7'h68;
    i3c_env                                       env;
    i3c_env_cfg                                   cfg;
    i3c_device_cfg                                dut;
    virtual vhdl_tgt_app_if                       app;
    vhdl_tgt_seq                                  c;
    i3c_checker                                   chk;
    bit                                     [6:0] da;  // DUT
    bit                                     [6:0] va         [2];  // VIP targets
    uvm_tlm_analysis_fifo #(i3c_event_info)       events;
    `uvm_component_utils(vhdl_tgt_base_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      virtual i3c_if v;
      super.build_phase(phase);
      cfg = i3c_env_cfg::type_id::create("cfg");
      void'(uvm_config_db#(virtual i3c_if)::get(this, "", "ctl_vif", cfg.ctl.vif));
      void'(uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif));
      if (!uvm_config_db#(virtual vhdl_tgt_app_if)::get(this, "", "app_vif", app))
        `uvm_fatal("TB", "app_vif")
      // One VIP target below and one above the DUT in PID order
      for (int i = 0; i < 2; i++) begin
        i3c_device_cfg d = i3c_device_cfg::type_id::create($sformatf("dev%0d", i));
        void'(uvm_config_db#(virtual i3c_if)::get(this, "", $sformatf("tgt_vif%0d", i), v));
        d.pid = (i == 0) ? 48'h04A5_0000_2001 : 48'h04A5_0008_3002;
        d.bcr = 8'h06;
        d.dcr = 8'h40 + 8'(i);
        d.check_memory = 1;
        void'(cfg.add_target(v, d));
      end
      dut = i3c_device_cfg::type_id::create("dut");
      dut.pid = 48'h04A5_0004_2000;
      dut.bcr = 8'h07;
      dut.dcr = 8'h5A;
      dut.has_static_addr = 1;
      dut.static_addr = SA;
      dut.ibi_max = 8'd5;
      dut.check_memory = 1;
      cfg.add_dut(dut);
      uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
      env    = i3c_env::type_id::create("env", this);
      events = new("events", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      env.ctl.drv.event_ap.connect(events.analysis_export);
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      chk = env.chk;
      c   = vhdl_tgt_seq::type_id::create("c");
      c.set_sequencer(env.ctl.sqr);
      #2us;
      body();
      #3us;
      expect_eq(app.fsm_errors, 0, "illegal FSM states in the DUT");
      phase.drop_objection(this);
    endtask
    virtual task body();
    endtask

    function void expect_true(bit ok, string what);
      if (!ok) `uvm_error("CHECK", what)
    endfunction
    function void expect_eq(longint unsigned got, longint unsigned want, string what);
      if (got != want) `uvm_error("CHECK", $sformatf("%s is %0h, expected %0h", what, got, want))
    endfunction
    function i3c_byte_q q(int n, bit [7:0] a = 0, bit [7:0] b = 0, bit [7:0] d = 0);
      i3c_byte_q r;
      if (n > 0) r.push_back(a);
      if (n > 1) r.push_back(b);
      if (n > 2) r.push_back(d);
      return r;
    endfunction
    function i3c_byte_q ramp(int n, bit [7:0] first);
      i3c_byte_q r;
      for (int i = 0; i < n; i++) r.push_back(first + 8'(i));
      return r;
    endfunction

    // ENTDAA order must be VIP 0, DUT, VIP 1
    task init_bus(bit [6:0] a0 = 7'h11, bit [6:0] ad = 7'h20, bit [6:0] a1 = 7'h31);
      c.ccc_broadcast(CCC_RSTDAA_B);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.daa_addrs.push_back(a0);
      c.it.daa_addrs.push_back(ad);
      c.it.daa_addrs.push_back(a1);
      c.send();
      expect_eq(c.it.daa_found.size(), 3, "devices found by ENTDAA");
      if (c.it.daa_found.size() == 3)
        expect_eq(c.it.daa_found[1].pid, dut.pid, "second ENTDAA winner");
      va[0] = a0;
      da = ad;
      va[1] = a1;
      #100ns;
      expect_true(app.da_vld && app.da == ad, "address stored by the DUT");
    endtask

    task alive(string after);
      i3c_byte_q d;
      c.ccc_get(CCC_GETBCR, da, 1, d);
      expect_eq(c.it.status, I3C_ST_OK, {"DUT status after ", after});
    endtask

    task dut_ibi(bit [7:0] mdb, int n, bit [31:0] payload);
      app.ibi_mdb = mdb;
      app.ibi_len = 8'(n);
      app.ibi_payload = payload;
      app.ibi_req = 1;
    endtask

    task wait_ibi();
      for (int i = 0; i < 400 && app.ibi_req; i++) #1us;
      expect_true(!app.ibi_req, "IBI of the DUT finished");
      #2us;
    endtask
  endclass

  // Legacy I2C before address assignment
  class vhdl_tgt_i2c_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_i2c_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      c.i2c_write(SA, q(3, 8'h10, 8'hDE, 8'hAD));
      expect_eq(c.it.status, I3C_ST_OK, "I2C write");
      c.reg_read(SA, q(1, 8'h10), 2, d, 1, 0);
      expect_eq({d[0], d[1]}, 16'hDEAD, "I2C read");
      cfg.ctl.timing.set_i2c_speed(I3C_I2C_FMP);
      cfg.limits.set_i2c_speed(I3C_I2C_FMP);
      c.i2c_write(SA, ramp(12, 8'h40));
      c.reg_read(SA, q(1, 8'h40), 11, d, 1, 0);
      expect_eq(d[10], 8'h4B, "I2C read at 1 MHz");
      c.i2c_write(SA, q(2, 8'h01, 8'h77), 1);
      c.reg_read(SA, q(1, 8'h01), 1, d, 1, 1);
      expect_eq(d[0], 8'h77, "I2C read through 7'h7E");
      app.rx_ready = 0;
      c.i2c_write(SA, q(1));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "busy DUT refuses an I2C write");
      app.rx_ready = 1;
      init_bus();
      c.i2c_write(SA, q(1));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "static address after ENTDAA");
    endtask
  endclass

  class vhdl_tgt_daa_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_daa_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      init_bus();
      c.entdaa();
      expect_eq(c.it.daa_found.size(), 0, "devices left");
      c.ccc_set(CCC_SETNEWDA, da, q(1, {7'h45, 1'b0}));
      c.priv_read(7'h45, 1, d);
      expect_eq(c.it.status, I3C_ST_OK, "read at the new address");
      c.priv_read(da, 1, d);
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "read at the old address");
      c.ccc_broadcast(CCC_RSTDAA_B);
      expect_true(!app.da_vld, "address dropped by RSTDAA");
      c.ccc_set(CCC_SETDASA, SA, q(1, {7'h46, 1'b0}));
      expect_true(app.da_vld && app.da == 7'h46, "SETDASA");
      c.ccc_broadcast(CCC_SETAASA);
      expect_eq(app.da, 7'h46, "address kept during SETAASA");
      c.ccc_broadcast(CCC_RSTDAA_B);
      c.ccc_broadcast(CCC_SETAASA);
      expect_true(app.da_vld && app.da == SA, "SETAASA");
      c.ccc_get(CCC_GETPID, SA, 6, d);
      expect_eq(c.it.status, I3C_ST_OK, "GETPID at the static value");
      // Address with wrong parity: the DUT refuses it and comes again
      c.ccc_broadcast(CCC_RSTDAA_B);
      chk.expect_violation(I3C_DAA_PARITY, 1);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.err_daa_parity_round = 1;
      c.send();
      expect_eq(c.it.daa_found.size(), 3, "devices after a TE3 retry");
      expect_eq(app.te_count[3], 1, "TE3 pulses");
      // Wrong header inside ENTDAA
      c.ccc_broadcast(CCC_RSTDAA_B);
      chk.expect_violation(I3C_DAA_HEADER, 1);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.err_daa_hdr_round = 0;
      c.it.err_daa_hdr = 8'hF9;  // 7'h7C with the read bit
      c.send();
      expect_eq(app.te_count[4], 1, "TE4 pulses");
      init_bus();
      alive("TE4");
      // 7'h7E with the write bit is a wrong header too
      c.ccc_broadcast(CCC_RSTDAA_B);
      chk.expect_violation(I3C_DAA_HEADER, 1);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.err_daa_hdr_round = 0;
      c.send();
      expect_eq(app.te_count[4], 2, "TE4 pulses after 7E/W");
      // After Sr and 7'h7E/R the assignment goes on
      chk.expect_violation(I3C_DAA_HEADER, 1);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.err_daa_hdr_round = 0;
      c.it.err_daa_continue  = 1;
      c.send();
      expect_eq(c.it.daa_found.size(), 3, "devices after a wrong header and Sr");
      expect_eq(app.te_count[4], 3, "TE4 pulses after the continued ENTDAA");
      init_bus();
      alive("7E/W in ENTDAA");
    endtask
  endclass

  class vhdl_tgt_private_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_private_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      int lens[6] = '{1, 2, 3, 17, 64, 200};
      real mhz[5] = '{12.5, 10.0, 6.0, 2.0, 0.5};
      init_bus();
      foreach (lens[i]) begin
        d = ramp(lens[i], 8'(i * 7));
        d.push_front(8'h00);
        c.priv_write(da, d, i[0]);
        c.reg_read(da, q(1, 0), lens[i], d);
        expect_eq(d.size(), lens[i], "read length");
        expect_true(!c.it.segs[1].target_ended, "read aborted by the controller");
      end
      c.priv_read(da, 3, d);  // pointer after an abort
      app.read_len = 5;
      c.reg_read(da, q(1, 0), 20, d);
      expect_eq(d.size(), 5, "bytes before T = 0");
      app.read_len = 0;
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(da, q(3, 8'h40, 8'h11, 8'h22)));
      c.it.segs.push_back(i3c_seg::wr(va[0], q(2, 8'h40, 8'h33)));
      c.it.segs.push_back(i3c_seg::wr(da, q(1, 8'h40)));
      c.it.segs.push_back(i3c_seg::rd(da, 2));
      c.it.segs.push_back(i3c_seg::rd(va[1], 2));
      c.send();
      expect_eq({c.it.segs[3].data[0], c.it.segs[3].data[1]}, 16'h1122, "combined frame");
      app.rx_ready = 0;
      c.priv_write(da, q(1));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "busy DUT refuses a write");
      app.rx_ready  = 1;
      app.tx_enable = 0;
      c.priv_read(da, 1, d);
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "DUT without data refuses a read");
      app.tx_enable = 1;
      foreach (mhz[i]) begin
        cfg.ctl.timing = new("t");
        cfg.ctl.timing.set_sdr_mhz(mhz[i]);
        c.priv_write(da, q(3, 8'h08, 8'(i), ~8'(i)));
        c.reg_read(da, q(1, 8'h08), 2, d);
        expect_eq({d[0], d[1]}, {8'(i), ~8'(i)}, $sformatf("read at %0.1f MHz", mhz[i]));
      end
    endtask
  endclass

  class vhdl_tgt_ccc_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_ccc_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      i3c_identify_seq id = i3c_identify_seq::type_id::create("id");
      init_bus();
      id.addr = da;
      id.start(env.ctl.sqr);
      expect_eq(id.pid, dut.pid, "GETPID");
      expect_eq(id.status, 0, "GETSTATUS");
      c.ccc_get(CCC_GETMRL, da, 3, d);
      expect_eq(d.size(), 3, "GETMRL length with a mandatory byte");
      if (d.size() == 3) expect_eq(d[2], 5, "IBI payload size in GETMRL");
      c.ccc_broadcast(CCC_SETMWL_B, q(2, 8'h00, 8'h40));
      c.ccc_get(CCC_GETMWL, da, 2, d);
      c.ccc_set(CCC_SETMWL_D, da, q(2, 8'h00, 8'h08));
      c.ccc_get(CCC_GETMWL, da, 2, d);
      expect_eq({d[0], d[1]}, 16'h0008, "MWL");
      c.ccc_broadcast(CCC_SETMRL_B, q(3, 8'h00, 8'h20, 8'h04));
      c.ccc_set(CCC_SETMRL_D, da, q(3, 8'h00, 8'h09, 8'h02));
      c.ccc_get(CCC_GETMRL, da, 3, d);
      expect_eq({d[0], d[1], d[2]}, 24'h000902, "MRL");
      c.reg_read(da, q(1, 0), 30, d);
      expect_eq(d.size(), 9, "read length under MRL");
      c.ccc_set(CCC_SETMWL_D, da, q(2, 8'h01, 8'h00));
      for (int i = 3; i >= 0; i--) begin
        c.ccc_broadcast(8'(CCC_ENTAS0_B + i));
        c.ccc_get(CCC_GETSTATUS, da, 2, d);
        expect_eq(d[1][7:6], i, "activity state");
        c.ccc_set(8'(CCC_ENTAS0_D + i), da, q(0));
        expect_eq(c.it.status, I3C_ST_OK, "direct ENTAS");
      end
      c.ccc_get(CCC_GETCAPS, da, 4, d);
      expect_eq(c.it.status, I3C_ST_OK, "GETCAPS");
      expect_true(d.size() >= 2 && d[1][3:0] == 4'h1, "GETCAPS reports I3C v1.1");
      c.ccc_get(CCC_GETMXDS, da, 5, d);
      expect_eq(c.it.status, I3C_ST_OK, "GETMXDS");
      expect_eq({d[0], d[1]}, 16'h0038, "GETMXDS bytes");
      c.ccc_get(CCC_GETACCCR, da, 1, d);
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "unsupported direct GET");
      c.ccc_set(CCC_SETGRPA, da, q(1, 8'h20));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "unsupported direct SET");
      c.ccc_broadcast(CCC_SETBUSCON, q(1, 8'h01));
      alive("an unsupported broadcast CCC");
      for (int k = 1; k <= 2; k++) begin
        void'(c.make(I3C_OP_CCC_DIRECT));
        c.it.ccc = CCC_RSTACT_D;
        c.it.has_def = 1;
        c.it.def_byte = 8'h80 + 8'(k);
        c.it.segs.push_back(i3c_seg::rd(da, 1));
        c.send();
        expect_eq(c.it.segs[0].data[0], 8'h01, "reset time");
      end
      // Three devices in one CCC, then a private transfer in the same frame
      void'(c.make(I3C_OP_CCC_DIRECT));
      c.it.ccc = CCC_GETDCR;
      c.it.no_stop = 1;
      c.it.segs.push_back(i3c_seg::rd(va[0], 1));
      c.it.segs.push_back(i3c_seg::rd(da, 1));
      c.it.segs.push_back(i3c_seg::rd(va[1], 1));
      c.send();
      expect_eq(c.it.segs[1].data[0], dut.dcr, "GETDCR to several targets");
      c.priv_write(da, q(2, 8'h05, 8'h55));
      #1us;
      expect_eq(app.mem[5], 8'h55, "private write after a CCC");
      // Early end of a GET by the controller
      c.ccc_get(CCC_GETPID, da, 2, d);
      expect_eq(d.size(), 2, "aborted GETPID");
      alive("an aborted GETPID");
    endtask
  endclass

  class vhdl_tgt_event_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_event_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_event_info         e;
      i3c_byte_q             d;
      i3c_target_request_seq s = i3c_target_request_seq::type_id::create("s");
      init_bus();
      for (int n = 0; n <= 4; n++) begin
        dut_ibi(8'hA0 + 8'(n), n, 32'h44332211);
        wait_ibi();
        if (!events.try_get(e)) begin
          `uvm_error("CHECK", "no IBI seen")
          continue;
        end
        expect_eq(e.addr, da, "IBI address");
        expect_true(e.acked, "IBI acknowledged");
        expect_eq(e.payload.size(), n + 1, "IBI payload size");
        expect_eq(e.payload[0], 8'hA0 + 8'(n), "mandatory byte");
        if (n > 0) expect_eq(e.payload[n], 8'h11 * 8'(n), "last payload byte");
      end
      // Payload limit
      c.ccc_set(CCC_SETMRL_D, da, q(3, 8'h01, 8'h00, 8'h02));
      dut_ibi(8'h01, 4, 32'h44332211);
      wait_ibi();
      events.get(e);
      expect_eq(e.payload.size(), 2, "IBI payload under the limit");
      // Arbitration with VIP targets: VIP 0 is lower, VIP 1 is higher
      for (int t = 0; t < 2; t++) begin
        s = i3c_target_request_seq::type_id::create("s");
        s.payload = q(1, 8'h70 + 8'(t));
        fork
          s.start(env.tgt[t].sqr);
          dut_ibi(8'h60, 0, 0);
        join
        wait_ibi();
        events.get(e);
        expect_eq(e.addr, (t == 0) ? va[0] : da, "winner of the arbitration");
        events.get(e);
        expect_eq(e.addr, (t == 0) ? da : va[1], "loser of the arbitration");
      end
      // Joins a START of the controller
      dut_ibi(8'h33, 0, 0);
      c.priv_write(va[0], q(2, 8'h07, 8'h70));
      wait_ibi();
      events.get(e);
      expect_eq(e.addr, da, "IBI during a controller START");
      // Refused and retried
      cfg.ctl.ibi_accept = 0;
      dut_ibi(8'h34, 1, 8'h99);
      #20us;
      expect_true(app.ibi_req && app.ibi_refused > 0, "IBI refused");
      cfg.ctl.ibi_accept = 1;
      wait_ibi();
      while (events.try_get(e));
      expect_true(e.acked && e.payload.size() == 2, "IBI accepted after retries");
      // Controller cuts the payload
      cfg.ctl.ibi_max_bytes = 1;
      dut_ibi(8'h35, 1, 8'h99);
      wait_ibi();
      cfg.ctl.ibi_max_bytes = 256;
      while (events.try_get(e));
      alive("a shortened IBI");
      // Switched off
      c.ccc_set(CCC_DISEC_D, da, q(1, 8'h01));
      dut_ibi(8'h36, 0, 0);
      #20us;
      expect_eq(events.used(), 0, "IBIs after DISEC");
      c.ccc_broadcast(CCC_ENEC_B, q(1, 8'h01));
      wait_ibi();
      expect_eq(events.used(), 1, "IBIs after ENEC");
      while (events.try_get(e));
      // Hot-join on an idle bus, then during a START
      c.ccc_broadcast(CCC_RSTDAA_B);
      app.hj_req = 1;
      for (int i = 0; i < 400 && app.hj_req; i++) #1us;
      expect_true(!app.hj_req, "hot-join finished");
      expect_eq(events.used(), 1, "hot-joins seen");
      while (events.try_get(
          e
      ))
        expect_true(e.kind == I3C_REQ_HOT_JOIN && e.acked, "hot-join event");
      init_bus();
      c.ccc_broadcast(CCC_RSTDAA_B);
      app.hj_req = 1;
      #200ns;
      c.simple(I3C_OP_BUS_CHECK);
      #200ns;
      expect_true(!app.hj_req, "hot-join during a controller START");
      c.ccc_broadcast(CCC_DISEC_B, q(1, 8'h08));
      while (events.try_get(e));
      app.hj_req = 1;
      #300us;
      expect_eq(events.used(), 0, "hot-joins after DISEC");
      app.hj_req = 0;
    endtask
  endclass

  class vhdl_tgt_error_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_error_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      bit [7:0] bad[8] = '{
          {7'h3E, 1'b0},
          {7'h5E, 1'b0},
          {7'h6E, 1'b0},
          {7'h76, 1'b0},
          {7'h7A, 1'b0},
          {7'h7C, 1'b0},
          {7'h7F, 1'b0},
          {7'h7E, 1'b1}
      };
      init_bus();
      chk.expect_violation(I3C_FRM_RESERVED_HEADER, 8);
      foreach (bad[i]) begin
        void'(c.make(I3C_OP_CCC_BCAST));
        c.it.ccc = CCC_ENTAS0_B;
        c.it.err_bcast_en = 1;
        c.it.err_bcast_hdr = bad[i];
        c.send();
        expect_eq(app.te_count[0], i + 1, $sformatf("TE0 pulses after header %02h", bad[i]));
        chk.expect_violation(I3C_FRM_BCAST_NACK, 1);
        c.priv_read(da, 1, d);
        expect_true(c.it.status != I3C_ST_OK, "DUT deaf after TE0");
        c.simple(I3C_OP_HDR_EXIT);
        alive("TE0");
      end
      chk.expect_violation(I3C_CCC_CODE_PARITY, 1);
      void'(c.make(I3C_OP_CCC_BCAST));
      c.it.ccc = CCC_RSTDAA_B;
      c.it.err_ccc_parity = 1;
      c.send();
      expect_eq(app.te_count[1], 1, "TE1 pulses");
      expect_true(app.da_vld, "corrupted RSTDAA not executed");
      c.simple(I3C_OP_HDR_EXIT);
      alive("TE1");
      c.ccc_get(CCC_GETSTATUS, da, 2, d);
      expect_eq(d[1][5], 1, "protocol error in GETSTATUS");
      c.ccc_get(CCC_GETSTATUS, da, 2, d);
      expect_eq(d[1][5], 0, "protocol error cleared by GETSTATUS");
      chk.expect_violation(I3C_FRM_WR_PARITY, 1);
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(da, ramp(5, 8'h60)));
      c.it.segs[0].err_parity_idx = 2;
      c.send();
      #100ns;
      expect_eq(app.te_count[2], 1, "TE2 pulses, private write");
      expect_true(app.mem[8'h60] == 8'h61 && app.mem[8'h61] == 0, "bytes after the error dropped");
      chk.expect_violation(I3C_CCC_DATA_PARITY, 2);
      void'(c.make(I3C_OP_CCC_BCAST));
      c.it.ccc = CCC_SETMWL_B;
      c.it.ccc_data = q(2, 8'h00, 8'h11);
      c.it.err_def_parity = 1;
      c.send();
      void'(c.make(I3C_OP_CCC_DIRECT));
      c.it.ccc = CCC_SETMWL_D;
      c.it.segs.push_back(i3c_seg::wr(da, q(2, 8'h00, 8'h11)));
      c.it.segs[0].err_parity_idx = 1;
      c.send();
      expect_eq(app.te_count[2], 3, "TE2 pulses, CCC data");
      c.ccc_get(CCC_GETMWL, da, 2, d);  // scoreboard compares with 256
      chk.expect_violation(I3C_CCC_DIRECTION, 2);
      c.ccc_get(CCC_SETMWL_D, da, 2, d);
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "SET with read bit");
      c.ccc_set(CCC_GETPID, da, q(1));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "GET with write bit");
      expect_eq(app.te_count[5], 2, "TE5 pulses");
      alive("TE5");
      expect_eq(app.te_count[6], 0, "TE6 pulses");
      // HDR
      c.ccc_broadcast(CCC_ENTHDR0);
      c.simple(I3C_OP_HDR_EXIT);
      alive("HDR exit");
      c.simple(I3C_OP_HDR_EXIT);
      alive("an extra HDR exit");
      expect_eq(app.te_count[0], 8, "TE0 pulses at the end");
    endtask
  endclass

  class vhdl_tgt_reset_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_reset_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      init_bus();
      c.target_reset(8'h00);
      #100ns;
      expect_eq(app.periph_resets + app.chip_resets, 0, "no reset requested");
      c.target_reset(8'h01);
      #100ns;
      expect_eq(app.periph_resets, 1, "peripheral reset");
      expect_eq(app.chip_resets, 0, "chip resets after a peripheral reset");
      alive("a peripheral reset");
      c.target_reset(8'h02);
      #100ns;
      expect_eq(app.chip_resets, 1, "whole target reset");
      expect_true(!app.da_vld, "address lost");
      init_bus();
      // Default action twice: peripheral, then escalation
      c.simple(I3C_OP_TARGET_RESET);
      #100ns;
      expect_eq(app.chip_resets, 1, "first default reset is not a chip reset");
      expect_eq(app.periph_resets, 2, "first default reset");
      c.simple(I3C_OP_TARGET_RESET);
      #100ns;
      expect_eq(app.chip_resets, 2, "escalated reset");
      init_bus();
      // GETSTATUS between two default resets cancels the escalation
      c.simple(I3C_OP_TARGET_RESET);
      c.ccc_get(CCC_GETSTATUS, da, 2, d);
      c.simple(I3C_OP_TARGET_RESET);
      #100ns;
      expect_eq(app.chip_resets, 2, "no escalation after GETSTATUS");
      alive("two separate resets");
      void'(c.make(I3C_OP_CCC_DIRECT));
      c.it.ccc = CCC_RSTACT_D;
      c.it.has_def = 1;
      c.it.def_byte = 8'h02;
      c.it.no_stop = 1;
      c.it.segs.push_back(i3c_seg::wr(da, {}));
      c.send();
      expect_eq(c.it.status, I3C_ST_OK, "direct RSTACT");
      c.simple(I3C_OP_TARGET_RESET);
      #100ns;
      expect_eq(app.chip_resets, 3, "reset after direct RSTACT");
    endtask
  endclass

  class vhdl_tgt_random_test extends vhdl_tgt_base_test;
    `uvm_component_utils(vhdl_tgt_random_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_random_traffic_seq s = i3c_random_traffic_seq::type_id::create("s");
      bit done = 0;
      int unsigned n = 400;
      void'($value$plusargs("I3C_ITEMS=%d", n));
      init_bus();
      chk.set_severity(I3C_LEN_MWL, UVM_INFO);
      s.n_items = n;
      s.da.push_back(da);
      s.da.push_back(va[0]);
      s.da.push_back(da);
      s.da.push_back(va[1]);
      cfg.ctl.timing.set_sdr_mhz(12.5);
      fork
        begin
          s.start(env.ctl.sqr);
          done = 1;
        end
        while (!done) begin
          #(($urandom_range(40, 5)) * 1us);
          if (!done) begin
            dut_ibi(8'($urandom), $urandom_range(4), $urandom);
            wait (!app.ibi_req);
          end
        end
        while (!done) begin
          i3c_target_request_seq r = i3c_target_request_seq::type_id::create("r");
          #(($urandom_range(40, 5)) * 1us);
          r.payload = ramp($urandom_range(5, 1), 8'($urandom));
          if (!done) r.start(env.tgt[$urandom_range(1)].sqr);
        end
      join
      #5us;
      expect_true(app.ibi_acked > 5, "DUT raised IBIs");
      expect_eq(
          app.overflows + app.stalls + app.te_count[0] + app.te_count[1] + app.te_count[2] +
                app.te_count[6],
          0, "DUT errors in legal traffic");
    endtask
  endclass
endpackage
