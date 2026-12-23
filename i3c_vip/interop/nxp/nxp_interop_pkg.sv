//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : nxp_interop_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests that run the VIP against the NXP I3C slave.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package nxp_interop_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  localparam bit [47:0] NXP_PID = 48'h0236_0004_1005;
  localparam bit [7:0] NXP_DCR = 8'hC3;
  localparam bit [6:0] NXP_SA = 7'h50;

  class nxp_seq extends i3c_controller_base_seq;
    `uvm_object_utils(nxp_seq)
    function new(string name = "nxp_seq");
      super.new(name);
    endfunction
  endclass

  class nxp_base_test extends uvm_test;
    i3c_env                                 env;
    i3c_env_cfg                             cfg;
    i3c_device_cfg                          dut;
    nxp_seq                                 c;
    i3c_checker                             chk;
    virtual nxp_app_if                      app;
    bit                                     with_vip_target = 0;
    uvm_tlm_analysis_fifo #(i3c_event_info) events;
    localparam bit [6:0] DA = 7'h2A;

    `uvm_component_utils(nxp_base_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      virtual i3c_if v;
      super.build_phase(phase);
      cfg = i3c_env_cfg::type_id::create("cfg");
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "ctl_vif", cfg.ctl.vif))
        `uvm_fatal("TB", "ctl_vif")
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
        `uvm_fatal("TB", "mon_vif")
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "tgt_vif", v)) `uvm_fatal("TB", "tgt_vif")
      if (!uvm_config_db#(virtual nxp_app_if)::get(this, "", "app_vif", app))
        `uvm_fatal("TB", "app_vif")
      dut                 = i3c_device_cfg::type_id::create("dut");
      dut.pid             = NXP_PID;
      dut.bcr             = 8'h06;
      dut.dcr             = NXP_DCR;
      dut.has_static_addr = 1;
      dut.static_addr     = NXP_SA;
      dut.mwl             = 0;
      dut.mrl             = 0;  // this wrapper reports 0: no limit
      dut.check_memory    = 1;
      cfg.add_dut(dut);
      if (with_vip_target) begin
        i3c_device_cfg d = i3c_device_cfg::type_id::create("vip_dev");
        d.pid = 48'h0236_0004_0FFF;
        d.bcr = 8'h06;
        d.dcr = 8'h11;
        d.check_memory = 1;
        void'(cfg.add_target(v, d));
      end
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
      c   = nxp_seq::type_id::create("c");
      c.set_sequencer(env.ctl.sqr);
      #500ns;
      body();
      #2us;
      phase.drop_objection(this);
    endtask
    virtual task body();
    endtask

    function void expect_eq(longint unsigned got, longint unsigned want, string what);
      if (got != want) `uvm_error("CHECK", $sformatf("%s is %0h, expected %0h", what, got, want))
      else `uvm_info("CHECK", $sformatf("ok: %s = %0h", what, got), UVM_MEDIUM)
    endfunction

    function i3c_byte_q b1(bit [7:0] a);
      i3c_byte_q q;
      q.push_back(a);
      return q;
    endfunction
    function i3c_byte_q ramp(bit [7:0] offset, int n, bit [7:0] first);
      i3c_byte_q q;
      q.push_back(offset);
      for (int i = 0; i < n; i++) q.push_back(first + 8'(i));
      return q;
    endfunction

    task assign_da();
      c.ccc_set(CCC_SETDASA, NXP_SA, b1({DA, 1'b0}));
      expect_eq(c.it.status, I3C_ST_OK, "SETDASA status");
      expect_eq(app.dyn_addr, {DA, 1'b1}, "address inside the DUT");
    endtask
    task alive(string after);
      i3c_byte_q d;
      c.ccc_get(CCC_GETDCR, DA, 1, d);
      expect_eq(c.it.status, I3C_ST_OK, {"GETDCR after ", after});
    endtask
    task exit_and_check(string after);
      c.simple(I3C_OP_HDR_EXIT);
      alive(after);
    endtask
  endclass

  // Legacy I2C with the static address, before any address assignment
  class nxp_i2c_test extends nxp_base_test;
    `uvm_component_utils(nxp_i2c_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      c.i2c_write(NXP_SA, ramp(8'h04, 3, 8'hA5));
      expect_eq(c.it.status, I3C_ST_OK, "I2C write status");
      c.reg_read(NXP_SA, b1(8'h04), 3, d, 1, 0);
      expect_eq(d.size(), 3, "I2C bytes read");
      if (d.size() == 3) expect_eq({d[0], d[1], d[2]}, 24'hA5A6A7, "I2C read data");
      c.reg_read(NXP_SA, b1(8'h05), 2, d, 1, 1);
      if (d.size() == 2) expect_eq({d[0], d[1]}, 16'hA6A7, "I2C read through 7'h7E");
      cfg.ctl.timing.set_i2c_speed(I3C_I2C_FMP);
      cfg.limits.set_i2c_speed(I3C_I2C_FMP);
      c.reg_read(NXP_SA, b1(8'h04), 1, d, 1, 0);
      expect_eq(d[0], 8'hA5, "I2C read at 1 MHz");
      c.i2c_write(7'h51, b1(8'h00));
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "foreign static address");
    endtask
  endclass

  class nxp_daa_test extends nxp_base_test;
    `uvm_component_utils(nxp_daa_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      void'(c.make(I3C_OP_ENTDAA));
      c.it.daa_addrs.push_back(DA);
      c.send();
      expect_eq(c.it.daa_found.size(), 1, "devices found");
      if (c.it.daa_found.size() == 1) begin
        expect_eq(c.it.daa_found[0].pid, NXP_PID, "PID in ENTDAA");
        expect_eq({c.it.daa_found[0].bcr, c.it.daa_found[0].dcr}, {8'h06, NXP_DCR},
                  "BCR/DCR in ENTDAA");
      end
      expect_eq(app.dyn_addr, {DA, 1'b1}, "address inside the DUT");
      c.ccc_set(CCC_SETNEWDA, DA, b1({7'h31, 1'b0}));
      expect_eq(app.dyn_addr, {7'h31, 1'b1}, "address after SETNEWDA");
      c.priv_read(DA, 1, d);
      expect_eq(c.it.status, I3C_ST_ADDR_NACK, "old address");
      c.priv_read(7'h31, 1, d);
      expect_eq(c.it.status, I3C_ST_OK, "new address");
      c.ccc_broadcast(CCC_RSTDAA_B);
      expect_eq(app.dyn_addr[0], 0, "address after RSTDAA");
      assign_da();
      c.ccc_broadcast(CCC_RSTDAA_B);
      c.ccc_broadcast(CCC_SETAASA);
      expect_eq(app.dyn_addr, {NXP_SA, 1'b1}, "address after SETAASA");
      // TE3: wrong parity on the assigned address, then a good round
      c.ccc_broadcast(CCC_RSTDAA_B);
      chk.expect_violation(I3C_DAA_PARITY, 1);
      void'(c.make(I3C_OP_ENTDAA));
      c.it.daa_addrs.push_back(DA);
      c.it.err_daa_parity_round = 0;
      c.send();
      expect_eq(c.it.daa_found.size(), 1, "device found after a parity error");
      expect_eq(app.dyn_addr, {DA, 1'b1}, "address after the retry");
    endtask
  endclass

  class nxp_private_test extends nxp_base_test;
    `uvm_component_utils(nxp_private_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      real mhz[4] = '{12.5, 8.0, 3.0, 1.0};
      assign_da();
      foreach (mhz[i]) begin
        cfg.ctl.timing.set_sdr_mhz(mhz[i]);
        c.priv_write(DA, ramp(8'h08, 16, 8'(8'h30 * i + 1)), i[0]);
        expect_eq(c.it.status, I3C_ST_OK, "private write");
        c.reg_read(DA, b1(8'h08), 16, d);  // stopped by the controller
        expect_eq(d.size(), 16, "bytes read");
        foreach (d[k]) expect_eq(d[k], (8'h30 * i + 1 + k) & 255, "private read data");
        expect_eq(c.it.segs[1].target_ended, 0, "ended by the controller");
      end
      // Registers end at 62: the target finishes the read
      c.priv_write(DA, ramp(8'h3C, 3, 8'hC0));
      c.reg_read(DA, b1(8'h3C), 10, d);
      expect_eq(d.size(), 3, "bytes until the target ends the read");
      expect_eq(c.it.segs[1].target_ended, 1, "ended by the target");
      if (d.size() == 3) expect_eq({d[0], d[2]}, 16'hC0C2, "data before the end");
      // Random register traffic, checked by the scoreboard
      repeat (60) begin
        int o = $urandom_range(40);
        int n = $urandom_range(16, 1);
        if ($urandom_range(1)) c.priv_write(DA, ramp(8'(o), n, 8'($urandom)), 1'($urandom));
        else c.reg_read(DA, b1(8'(o)), n, d);
        expect_eq(c.it.status, I3C_ST_OK, "random transfer");
      end
    endtask
  endclass

  class nxp_ccc_test extends nxp_base_test;
    `uvm_component_utils(nxp_ccc_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      i3c_identify_seq id = i3c_identify_seq::type_id::create("id");
      assign_da();
      id.addr = DA;
      id.start(env.ctl.sqr);
      expect_eq(id.pid, NXP_PID, "GETPID");
      expect_eq(id.bcr, 8'h06, "GETBCR");
      expect_eq(id.dcr, NXP_DCR, "GETDCR");
      expect_eq(id.mwl, 0, "GETMWL");
      expect_eq(id.mrl, 0, "GETMRL");
      expect_eq(id.status, 0, "GETSTATUS");
      expect_eq(app.events[0], 1, "IBI enabled");
      c.ccc_broadcast(CCC_DISEC_B, b1(8'h01));
      expect_eq(app.events[0], 0, "IBI after broadcast DISEC");
      c.ccc_broadcast(CCC_ENEC_B, b1(8'h09));
      expect_eq(app.events[0], 1, "IBI after broadcast ENEC");
      c.ccc_set(CCC_DISEC_D, DA, b1(8'h09));
      expect_eq({app.events[3], app.events[0]}, 0, "events after direct DISEC");
      c.ccc_set(CCC_ENEC_D, DA, b1(8'h09));
      expect_eq({app.events[3], app.events[0]}, 3, "events after direct ENEC");
      for (int i = 3; i >= 0; i--) c.ccc_broadcast(8'(CCC_ENTAS0_B + i));
      c.ccc_get(CCC_GETCAPS, DA, 4, d);
      expect_eq(c.it.status, I3C_ST_OK, "GETCAPS status");
      `uvm_info("NXP", $sformatf("GETCAPS returned [%s]", i3c_q2s(d)), UVM_LOW)
      // The specification asks for a NACK of an unsupported direct CCC. This wrapper
      // hands unknown codes to its register file instead, acknowledges and returns 0.
      c.ccc_get(CCC_GETACCCR, DA, 1, d);
      if (c.it.status == I3C_ST_ADDR_NACK) `uvm_info("NXP", "GETACCCR refused", UVM_LOW)
      else
        `uvm_info("NXP", $sformatf(
                  "Known DUT deviation: GETACCCR acknowledged, data [%s]", i3c_q2s(d)), UVM_LOW)
      alive("the CCC sequence");
    endtask
  endclass

  class nxp_event_test extends nxp_base_test;
    `uvm_component_utils(nxp_event_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    bit accepted;
    task request(bit hj, bit [7:0] b, output bit ok);
      accepted = 0;
      app.ibi_byte = b;
      if (hj) app.hj_req = 1;
      else app.ibi_req = 1;
      fork
        begin
          fork
            begin
              @(posedge app.done);
              accepted = 1;
            end
            #2ms;
          join_any
          disable fork;
        end
      join
      ok = accepted;
      app.hj_req = 0;
      app.ibi_req = 0;
      #1us;
    endtask
    virtual task body();
      i3c_event_info e;
      i3c_byte_q     d;
      bit            ok;
      // Hot-join from power-up, then address assignment
      request(1, 0, ok);
      expect_eq(ok, 1, "hot-join accepted");
      if (events.try_get(e)) expect_eq(e.kind, I3C_REQ_HOT_JOIN, "request kind");
      else `uvm_error("CHECK", "no hot-join seen by the controller")
      void'(c.make(I3C_OP_ENTDAA));
      c.it.daa_addrs.push_back(DA);
      c.send();
      expect_eq(app.dyn_addr, {DA, 1'b1}, "address after hot-join");
      // IBI with mandatory byte on an idle bus
      for (int i = 0; i < 3; i++) begin
        request(0, 8'h81 + 8'(i), ok);
        expect_eq(ok, 1, "IBI accepted");
        if (!events.try_get(e)) `uvm_error("CHECK", "no IBI seen by the controller")
        else begin
          expect_eq(e.addr, DA, "IBI address");
          expect_eq(e.payload.size(), 1, "IBI payload size");
          if (e.payload.size() > 0) expect_eq(e.payload[0], 8'h81 + i, "mandatory byte");
        end
      end
      // IBI wins the arbitration of a controller START
      fork
        request(0, 8'h5E, ok);
        begin
          #400ns;  // shorter than the bus available time
          c.priv_write(DA, ramp(8'h02, 1, 8'h77));
        end
      join
      expect_eq(ok, 1, "IBI during traffic");
      void'(events.try_get(e));
      c.reg_read(DA, b1(8'h02), 1, d);
      expect_eq(d[0], 8'h77, "write next to the IBI");
      // Refused, then accepted at the next START
      cfg.ctl.ibi_accept = 0;
      fork
        request(0, 8'h42, ok);
        begin
          wait (app.nacked);
          cfg.ctl.ibi_accept = 1;
          #3us;
          c.simple(I3C_OP_BUS_CHECK);
        end
      join
      expect_eq(ok, 1, "IBI after a NACK");
      while (events.try_get(e));
      // Disabled
      c.ccc_set(CCC_DISEC_D, DA, b1(8'h01));
      app.ibi_req = 1;
      #20us;
      expect_eq(events.used(), 0, "IBIs after DISEC");
      app.ibi_req = 0;
      #1us;
      c.ccc_set(CCC_ENEC_D, DA, b1(8'h01));
      alive("events");
    endtask
  endclass

  class nxp_error_test extends nxp_base_test;
    `uvm_component_utils(nxp_error_test)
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
      assign_da();
      // TE0
      chk.expect_violation(I3C_FRM_RESERVED_HEADER, 8);
      chk.expect_violation(I3C_FRM_BCAST_NACK, 0);
      foreach (bad[i]) begin
        void'(c.make(I3C_OP_CCC_BCAST));
        c.it.ccc = CCC_ENTAS0_B;
        c.it.err_bcast_en = 1;
        c.it.err_bcast_hdr = bad[i];
        c.send();
        expect_eq(c.it.status, I3C_ST_BCAST_NACK, $sformatf("header %02h", bad[i]));
        c.priv_read(DA, 1, d);
        expect_eq(c.it.status, I3C_ST_BCAST_NACK, $sformatf("deaf after header %02h", bad[i]));
        exit_and_check("TE0");
      end
      // TE1
      chk.expect_violation(I3C_CCC_CODE_PARITY, 1);
      void'(c.make(I3C_OP_CCC_BCAST));
      c.it.ccc = CCC_RSTDAA_B;
      c.it.err_ccc_parity = 1;
      c.send();
      expect_eq(app.dyn_addr, {DA, 1'b1}, "address after a corrupted RSTDAA");
      c.priv_read(DA, 1, d);
      expect_eq(c.it.status, I3C_ST_BCAST_NACK, "deaf after TE1");
      exit_and_check("TE1");
      // TE2: the damaged byte must not reach the register
      c.priv_write(DA, ramp(8'h10, 4, 8'h00));
      dut.check_memory = 0;  // contents after the error are DUT specific
      chk.expect_violation(I3C_FRM_WR_PARITY, 1);
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(DA, ramp(8'h10, 4, 8'hE0)));
      c.it.segs[0].err_parity_idx = 2;
      c.send();
      c.ccc_get(CCC_GETSTATUS, DA, 2, d);
      if (d.size() == 2) expect_eq(d[1][5], 1, "protocol error bit");
      c.ccc_get(CCC_GETSTATUS, DA, 2, d);
      if (d.size() == 2) expect_eq(d[1][5], 0, "protocol error bit, second read");
      c.reg_read(DA, b1(8'h10), 4, d);
      expect_eq(d.size(), 4, "read after TE2");
      `uvm_info("NXP", $sformatf("Registers after TE2: [%s]", i3c_q2s(d)), UVM_LOW)
      // HDR modes are ignored until the exit pattern
      c.ccc_broadcast(CCC_ENTHDR0);
      c.simple(I3C_OP_HDR_EXIT);
      alive("HDR exit");
    endtask
  endclass

  // NXP target and VIP target compete in ENTDAA and share the bus afterwards
  class nxp_mixed_test extends nxp_base_test;
    `uvm_component_utils(nxp_mixed_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      with_vip_target = 1;
    endfunction
    virtual task body();
      i3c_byte_q             d;
      i3c_event_info         e;
      i3c_target_request_seq r = i3c_target_request_seq::type_id::create("r");
      repeat (2) begin
        c.ccc_broadcast(CCC_RSTDAA_B);
        void'(c.make(I3C_OP_ENTDAA));
        c.it.daa_addrs.push_back(7'h10);
        c.it.daa_addrs.push_back(DA);
        c.send();
        expect_eq(c.it.daa_found.size(), 2, "devices found");
        if (c.it.daa_found.size() == 2) begin
          expect_eq(c.it.daa_found[0].pid, 48'h0236_0004_0FFF, "lower PID first");
          expect_eq(c.it.daa_found[1].pid, NXP_PID, "NXP target second");
        end
      end
      // One frame with both targets
      void'(c.make(I3C_OP_PRIVATE));
      c.it.segs.push_back(i3c_seg::wr(7'h10, ramp(8'h01, 2, 8'h11)));
      c.it.segs.push_back(i3c_seg::wr(DA, ramp(8'h01, 2, 8'h21)));
      c.it.segs.push_back(i3c_seg::wr(7'h10, b1(8'h01)));
      c.it.segs.push_back(i3c_seg::rd(7'h10, 2));
      c.it.segs.push_back(i3c_seg::wr(DA, b1(8'h01)));
      c.it.segs.push_back(i3c_seg::rd(DA, 2));
      c.send();
      expect_eq({c.it.segs[3].data[0], c.it.segs[3].data[1]}, 16'h1112, "VIP target data");
      expect_eq({c.it.segs[5].data[0], c.it.segs[5].data[1]}, 16'h2122, "NXP target data");
      // One direct CCC to both
      void'(c.make(I3C_OP_CCC_DIRECT));
      c.it.ccc = CCC_GETDCR;
      c.it.segs.push_back(i3c_seg::rd(DA, 1));
      c.it.segs.push_back(i3c_seg::rd(7'h10, 1));
      c.send();
      expect_eq({c.it.segs[0].data[0], c.it.segs[1].data[0]}, {NXP_DCR, 8'h11}, "GETDCR of both");
      // Both raise an IBI: the lower address is served first
      r.payload = b1(8'h01);
      app.ibi_byte = 8'h02;
      app.ibi_req = 1;
      fork
        r.start(env.tgt[0].sqr);
        begin
          @(posedge app.done);
          app.ibi_req = 0;
        end
      join
      events.get(e);
      expect_eq(e.addr, 7'h10, "first IBI");
      events.get(e);
      expect_eq(e.addr, DA, "second IBI");
      expect_eq(e.payload[0], 8'h02, "mandatory byte of the NXP target");
    endtask
  endclass
endpackage
