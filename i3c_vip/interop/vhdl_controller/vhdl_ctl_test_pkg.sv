//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : vhdl_ctl_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of the VHDL controller of the I3C Controller and
//                Target. The environment has no VIP controller. VIP targets
//                answer, monitor, checker and scoreboard judge the bus, and
//                the test compares what the host side reports with what the
//                monitor decoded.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package vhdl_ctl_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  import i3c_host_pkg::*;

  // Response codes of the core
  localparam int R_OK = 0, R_NO_BCAST = 1, R_NACK_ADDR = 2, R_NACK_DATA = 3,
                 R_STALL = 4, R_BAD_CMD = 5, R_SHORT = 6, R_DAA_FAIL = 7;

  // One command of the core with quiet defaults
  class i3c_host_cmd;
    i3c_host_cmd_t c;
    function new();
      c      = '{default: '0};
      c.stop = 1;
    endfunction
  endclass

  class i3c_ctl_base_test extends uvm_test;
    i3c_env                                    env;
    i3c_env_cfg                                cfg;
    i3c_checker                                chk;
    virtual i3c_host_if                        h;
    i3c_target_state                           st     [$];
    i3c_target_app                             app    [$];
    bit                                  [6:0] da     [4];
    int unsigned                               status,     len;  // last response
    uvm_tlm_analysis_fifo #(i3c_bus_seg)       segs,       ibis;
    `uvm_component_utils(i3c_ctl_base_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      virtual i3c_if v;
      super.build_phase(phase);
      cfg = i3c_env_cfg::type_id::create("cfg");
      cfg.has_controller = 0;
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
        `uvm_fatal("TB", "mon_vif")
      if (!uvm_config_db#(virtual i3c_host_if)::get(this, "", "host_vif", h))
        `uvm_fatal("TB", "host_vif")
      for (int i = 0; i < 4; i++) begin
        i3c_device_cfg d = i3c_device_cfg::type_id::create($sformatf("dev%0d", i));
        if (!uvm_config_db#(virtual i3c_if)::get(this, "", $sformatf("tgt_vif%0d", i), v))
          `uvm_fatal("TB", "tgt_vif")
        d.check_memory = 1;
        case (i)
          0: begin
            d.pid = 48'h04A5_0010_1000;
            d.bcr = 8'h06;
            d.dcr = 8'hC6;
            d.has_static_addr = 1;
            d.static_addr = 7'h50;
          end
          1: begin
            d.pid = 48'h04A5_0000_2001;
            d.bcr = 8'h06;
            d.dcr = 8'h44;
          end
          2: begin
            d.pid = 48'h04A5_0008_3002;
            d.bcr = 8'h02;
            d.dcr = 8'h63;
            d.has_static_addr = 1;
            d.static_addr = 7'h52;
            d.mrl = 16'd16;
          end
          default: begin
            d.is_i2c_only = 1;
            d.has_static_addr = 1;
            d.static_addr = 7'h29;
          end
        endcase
        void'(cfg.add_target(v, d));
      end
      uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
      env  = i3c_env::type_id::create("env", this);
      segs = new("segs", this);
      ibis = new("ibis", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      env.mon.ap.connect(segs.analysis_export);
      env.mon.ap.connect(ibis.analysis_export);
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      chk = env.chk;
      foreach (env.tgt[i]) begin
        st.push_back(env.tgt[i].drv.st);
        app.push_back(env.tgt[i].drv.app);
      end
      #1us;
      body();
      #3us;
      expect_eq(h.fsm_errors, 0, "illegal FSM states in the DUT");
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

    // Host commands -----------------------------------------------------------
    task send(i3c_host_cmd k, i3c_byte_q wr = {});
      i3c_bus_seg s, last;
      logic [3:0] r;
      while (segs.try_get(s));
      h.q.wr_q = wr;
      h.run(k.c, r, len);
      status = r;
      if (k.c.op != 0 || status inside {R_BAD_CMD, R_STALL}) return;
      // The segment is published at the STOP or, for a kept bus, at the next Sr
      if (!k.c.stop) return;
      while (segs.try_get(
          s
      ))
        if (s.kind inside {I3C_SEG_PRIVATE, I3C_SEG_I2C, I3C_SEG_CCC_DIRECT, I3C_SEG_CCC}) last = s;
      if (last == null) begin
        `uvm_error("CHECK", "the monitor saw no segment for this command")
        return;
      end
      if (last.kind == I3C_SEG_CCC) begin
        i3c_byte_q w = wr;
        if (k.c.db_en) w.push_front(k.c.db);
        same(w, last.data, "broadcast payload");
      end else begin
        expect_eq(last.addr, k.c.addr, "address on the bus");
        expect_eq(last.dir, k.c.rnw, "direction on the bus");
        expect_eq(last.ack, status != R_NACK_ADDR, "acknowledge reported by the host side");
        if (last.ack) begin
          if (k.c.rnw) same(h.q.rd_q, last.data, "read data at the host");
          else if (status == R_OK) same(wr, last.data, "write data on the bus");
        end
      end
    endtask

    function void same(i3c_byte_q a, i3c_byte_q b, string what);
      bit ok = (a.size() == b.size());
      if (ok) foreach (a[i]) if (a[i] != b[i]) ok = 0;
      if (!ok)
        `uvm_error("CHECK", $sformatf("%s: host [%s], bus [%s]", what, i3c_q2s(a), i3c_q2s(b)))
    endfunction

    task wr(bit [6:0] a, i3c_byte_q d, bit stop = 1, bit hdr7e = 1, bit i2c = 0);
      i3c_host_cmd k = new();
      k.c.addr  = a;
      k.c.len   = 16'(d.size());
      k.c.stop  = stop;
      k.c.hdr7e = hdr7e;
      k.c.i2c   = i2c;
      send(k, d);
    endtask
    task rd(bit [6:0] a, int n, bit stop = 1, bit hdr7e = 1, bit i2c = 0);
      i3c_host_cmd k = new();
      k.c.addr  = a;
      k.c.rnw   = 1;
      k.c.len   = 16'(n);
      k.c.stop  = stop;
      k.c.hdr7e = hdr7e;
      k.c.i2c   = i2c;
      send(k);
    endtask
    // Offset write, Sr, read
    task reg_rd(bit [6:0] a, bit [7:0] offset, int n, bit i2c = 0, bit hdr7e = 1);
      wr(a, q(1, offset), 0, hdr7e, i2c);
      if (status == R_OK) rd(a, n, 1, 0, i2c);
    endtask
    task ccc_b(bit [7:0] code, i3c_byte_q d = {}, bit stop = 1);
      i3c_host_cmd k = new();
      k.c.ccc_en = 1;
      k.c.ccc = code;
      k.c.len = 16'(d.size());
      k.c.stop = stop;
      send(k, d);
    endtask
    task ccc_w(bit [7:0] code, bit [6:0] a, i3c_byte_q d);
      i3c_host_cmd k = new();
      k.c.ccc_en = 1;
      k.c.ccc = code;
      k.c.addr = a;
      k.c.len = 16'(d.size());
      send(k, d);
    endtask
    task ccc_r(bit [7:0] code, bit [6:0] a, int n, bit stop = 1);
      i3c_host_cmd k = new();
      k.c.ccc_en = 1;
      k.c.ccc = code;
      k.c.addr = a;
      k.c.rnw = 1;
      k.c.len = 16'(n);
      k.c.stop = stop;
      send(k);
    endtask
    task simple(bit [1:0] op);
      i3c_host_cmd k = new();
      k.c.op = op;
      send(k);
    endtask

    // ENTDAA order is device 1, 2, 0
    task init_bus();
      ccc_b(CCC_RSTDAA_B);
      h.q.daa_ids.delete();
      h.q.daa_das.delete();
      h.q.daa_pool.delete();
      h.q.daa_pool.push_back(7'h11);
      h.q.daa_pool.push_back(7'h12);
      h.q.daa_pool.push_back(7'h10);
      h.q.daa_pool.push_back(7'h13);
      simple(1);
      expect_eq(status, R_OK, "ENTDAA status");
      expect_eq(h.q.daa_ids.size(), 3, "devices found by ENTDAA");
      da[0] = 7'h10;
      da[1] = 7'h11;
      da[2] = 7'h12;
      da[3] = 7'h29;
      for (int i = 0; i < 3; i++)
        expect_true(st[i].da_valid && st[i].da == da[i], "address stored by the target");
      if (h.q.daa_ids.size() == 3) begin
        int order[3] = '{1, 2, 0};
        foreach (order[i])
        expect_eq(h.q.daa_ids[i], {
                  cfg.tgt[order[i]].dev.pid, cfg.tgt[order[i]].dev.bcr, cfg.tgt[order[i]].dev.dcr},
                  "identity at the host");
      end
      h.ibi_accept  = '0;
      h.ibi_payload = '0;
      for (int i = 0; i < 3; i++) begin
        h.ibi_accept[da[i]]  = 1;
        h.ibi_payload[da[i]] = cfg.tgt[i].dev.ibi_has_mdb();
      end
    endtask

    task request(int t, i3c_req_kind_e kind, i3c_byte_q payload, output i3c_target_req r,
                 input bit passive = 0);
      i3c_target_request_seq s = i3c_target_request_seq::type_id::create("s");
      s.kind = kind;
      s.payload = payload;
      s.passive_only = passive;
      s.start(env.tgt[t].sqr);
      r = s.req_item;
    endtask

    // Takes one request from the host stream: header, then payload
    task host_event(output bit [7:0] header, output i3c_byte_q payload);
      bit [9:0] w;
      payload.delete();
      header = 0;
      for (int i = 0; i < 400 && h.q.ibi_q.size() == 0; i++) #100ns;
      if (h.q.ibi_q.size() == 0) begin
        `uvm_error("CHECK", "no request in the host stream")
        return;
      end
      w = h.q.ibi_q.pop_front();
      expect_true(w[8], "first word is a header");
      header = w[7:0];
      while (!w[9]) begin
        for (int i = 0; i < 400 && h.q.ibi_q.size() == 0; i++) #100ns;
        if (h.q.ibi_q.size() == 0) begin
          `uvm_error("CHECK", "request without last word")
          return;
        end
        w = h.q.ibi_q.pop_front();
        payload.push_back(w[7:0]);
      end
    endtask
  endclass

  class i3c_ctl_daa_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_daa_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      init_bus();
      simple(1);
      expect_eq(h.q.daa_ids.size(), 3, "no further device");
      ccc_w(CCC_SETNEWDA, da[0], q(1, {7'h30, 1'b0}));
      expect_eq(st[0].da, 7'h30, "address after SETNEWDA");
      rd(7'h30, 1);
      expect_eq(status, R_OK, "read at the new address");
      ccc_b(CCC_RSTDAA_B);
      ccc_w(CCC_SETDASA, 7'h50, q(1, {7'h48, 1'b0}));
      expect_eq(st[0].da, 7'h48, "address after SETDASA");
      ccc_b(CCC_SETAASA);
      expect_eq(st[2].da, 7'h52, "address after SETAASA");
      // Two devices, one address: the core reports the shortage
      ccc_b(CCC_RSTDAA_B);
      h.q.daa_ids.delete();
      h.q.daa_pool.delete();
      h.q.daa_pool.push_back(7'h11);
      h.q.daa_pool.push_back(7'h12);
      simple(1);
      expect_eq(status, R_DAA_FAIL, "status without a free address");
      expect_eq(h.q.daa_ids.size(), 2, "devices served before");
      // A target that refuses its address
      chk.expect_violation(I3C_DAA_NACK, 2);
      cfg.tgt[1].err_nack_da = 1;
      ccc_b(CCC_RSTDAA_B);
      h.q.daa_pool.delete();
      h.q.daa_pool.push_back(7'h11);
      h.q.daa_pool.push_back(7'h12);
      simple(1);
      expect_eq(status, R_DAA_FAIL, "status after two refusals");
      cfg.tgt[1].err_nack_da = 0;
      init_bus();
    endtask
  endclass

  class i3c_ctl_private_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_private_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_byte_q d;
      int lens[5] = '{1, 2, 7, 33, 200};
      init_bus();
      foreach (lens[i]) begin
        d = ramp(lens[i], 8'(i * 40));
        d.push_front(8'h00);
        wr(da[1], d, 1, i[0]);
        expect_eq(status, R_OK, "write status");
        reg_rd(da[1], 8'h00, lens[i]);
        expect_eq(status, R_OK, "read status");
        expect_eq(len, lens[i], "bytes read");
        void'(d.pop_front());
        same(h.q.rd_q, d, "read back");
      end
      // The target ends the read
      app[0].read_len = 3;
      reg_rd(da[0], 8'h00, 10);
      expect_eq(status, R_SHORT, "status of a short read");
      expect_eq(len, 3, "bytes of a short read");
      app[0].read_len = 0;
      // Refusals
      wr(7'h33, q(1));
      expect_eq(status, R_NACK_ADDR, "absent address");
      cfg.tgt[0].nack_percent = 100;
      rd(da[0], 1);
      expect_eq(status, R_NACK_ADDR, "busy target");
      cfg.tgt[0].nack_percent = 0;
      // Slow host: SCL stalls low between bytes
      h.stall_percent = 95;
      wr(da[1], ramp(9, 8'h20));
      reg_rd(da[1], 8'h20, 8);
      expect_eq(h.q.rd_q[7], 8'h28, "last byte with a slow host");
      h.stall_percent = 0;
      // Host starves a write: the core gives up after 90 us
      h.tx_hold = 1;
      wr(da[1], q(1));
      expect_eq(status, R_STALL, "status after starvation");
      h.tx_hold = 0;
      // Bus kept without a next command, then invalid command
      wr(da[1], q(1), 0);
      #120us;
      expect_eq(h.hold_timeouts, 1, "kept bus released by the 90 us limit");
      expect_true(!h.busy, "bus released after a kept frame");
      rd(da[1], 0);
      expect_eq(status, R_BAD_CMD, "read of zero bytes");
      // START, address and R without 7'h7E: legal only while IBIs are off
      ccc_b(CCC_DISEC_B, q(1, 8'h01));
      env.mon.start_da_read_is_ibi = 0;
      rd(da[1], 2, 1, 0);
      expect_eq(len, 2, "read without the broadcast header");
      env.mon.start_da_read_is_ibi = 1;
      ccc_b(CCC_ENEC_B, q(1, 8'h01));
      // Clock rates: 12.5 MHz with 40/60 duty, 5 MHz, 1 MHz
      foreach (lens[i])
        if (i < 3) begin
          h.t_pp_low  = (i == 0) ? 12'd10 : (i == 1) ? 12'd20 : 12'd100;
          h.t_pp_high = (i == 0) ? 12'd6 : (i == 1) ? 12'd20 : 12'd100;
          wr(da[0], q(3, 8'h40, 8'(i), ~8'(i)));
          reg_rd(da[0], 8'h40, 2);
          expect_eq({h.q.rd_q[0], h.q.rd_q[1]}, {8'(i), ~8'(i)}, "data at another clock rate");
        end
    endtask
  endclass

  class i3c_ctl_i2c_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_i2c_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      wr(7'h50, q(3, 8'h10, 8'hDE, 8'hAD), 1, 0, 1);
      expect_eq(status, R_OK, "I2C write to an I3C target");
      reg_rd(7'h50, 8'h10, 2, 1, 0);
      expect_eq({h.q.rd_q[0], h.q.rd_q[1]}, 16'hDEAD, "I2C read");
      reg_rd(7'h50, 8'h10, 2, 1, 1);
      expect_eq({h.q.rd_q[0], h.q.rd_q[1]}, 16'hDEAD, "I2C read through 7'h7E");
      init_bus();
      wr(7'h50, q(1), 1, 0, 1);
      expect_eq(status, R_NACK_ADDR, "static address after ENTDAA");
      wr(7'h29, q(3, 8'h00, 8'h12, 8'h34), 1, 0, 1);
      // Mixed frame: I2C, then I3C after Sr
      wr(7'h29, q(2, 8'h05, 8'h55), 0, 0, 1);
      wr(da[0], q(2, 8'h06, 8'h66), 1, 1, 0);
      expect_eq(app[0].mem[6], 8'h66, "I3C write after I2C in one frame");
      // Fast mode plus
      h.t_i2_low  = 104;
      h.t_i2_high = 96;
      cfg.limits.set_i2c_speed(I3C_I2C_FMP);
      foreach (cfg.tgt[i]) cfg.tgt[i].timing.set_i2c_speed(I3C_I2C_FMP);
      reg_rd(7'h29, 8'h00, 2, 1, 0);
      expect_eq({h.q.rd_q[0], h.q.rd_q[1]}, 16'h1234, "read at 1 MHz");
    endtask
  endclass

  class i3c_ctl_ccc_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_ccc_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      init_bus();
      for (int i = 0; i < 3; i++) begin
        ccc_r(CCC_GETPID, da[i], 6);
        expect_eq({h.q.rd_q[0], h.q.rd_q[1], h.q.rd_q[2], h.q.rd_q[3], h.q.rd_q[4], h.q.rd_q[5]},
                  cfg.tgt[i].dev.pid, "GETPID");
        ccc_r(CCC_GETBCR, da[i], 1);
        ccc_r(CCC_GETDCR, da[i], 1);
        expect_eq(h.q.rd_q[0], cfg.tgt[i].dev.dcr, "GETDCR");
        ccc_r(CCC_GETSTATUS, da[i], 2);
        ccc_r(CCC_GETCAPS, da[i], 4);
        expect_eq(status, R_SHORT, "GETCAPS shorter than asked");
      end
      ccc_b(CCC_SETMWL_B, q(2, 8'h00, 8'h40));
      ccc_b(CCC_SETMRL_B, q(3, 8'h00, 8'h20, 8'h04));
      ccc_r(CCC_GETMWL, da[1], 2);
      ccc_w(CCC_SETMRL_D, da[1], q(3, 8'h00, 8'h08, 8'h02));
      ccc_r(CCC_GETMRL, da[1], 3);
      expect_eq({h.q.rd_q[0], h.q.rd_q[1], h.q.rd_q[2]}, 24'h000802, "GETMRL");
      ccc_b(CCC_DISEC_B, q(1, 8'h0B));
      expect_true(!st[0].ibi_en && !st[1].hj_en, "events off");
      ccc_w(CCC_ENEC_D, da[0], q(1, 8'h01));
      expect_true(st[0].ibi_en && !st[1].ibi_en, "direct ENEC");
      ccc_b(CCC_ENEC_B, q(1, 8'h0B));
      ccc_b(CCC_ENTAS2_B);
      expect_eq(st[2].activity, 2, "activity state");
      // One CCC for three targets, then a private write in the same frame
      ccc_r(CCC_GETDCR, da[0], 1, 0);
      expect_eq(h.q.rd_q[0], cfg.tgt[0].dev.dcr, "first of three");
      rd(da[1], 1, 0, 0);
      expect_eq(h.q.rd_q[0], cfg.tgt[1].dev.dcr, "second of three");
      rd(da[2], 1, 0, 0);
      expect_eq(h.q.rd_q[0], cfg.tgt[2].dev.dcr, "third of three");
      wr(da[0], q(2, 8'h05, 8'h5A), 1, 1);
      expect_eq(app[0].mem[5], 8'h5A, "private write after a direct CCC");
      // Unsupported command
      ccc_r(CCC_GETMXDS, da[0], 2);
      expect_eq(status, R_NACK_ADDR, "refused CCC");
      // Defining byte
      begin
        i3c_host_cmd k = new();
        k.c.ccc_en = 1;
        k.c.ccc = CCC_RSTACT_D;
        k.c.db_en = 1;
        k.c.db = 8'h82;
        k.c.addr = da[1];
        k.c.rnw = 1;
        k.c.len = 1;
        send(k);
        expect_eq(h.q.rd_q[0], cfg.tgt[1].dev.rst_time_chip, "reset time");
      end
    endtask
  endclass

  class i3c_ctl_event_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_event_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      i3c_target_req r, r2;
      bit        [7:0] hd;
      i3c_byte_q       p;
      init_bus();
      request(0, I3C_REQ_IBI, q(1, 8'hA0), r);
      expect_true(r.acked, "IBI acknowledged");
      host_event(hd, p);
      expect_eq(hd, {da[0], 1'b1}, "IBI header");
      same(p, q(1, 8'hA0), "IBI payload");
      request(1, I3C_REQ_IBI, ramp(6, 8'h10), r);
      host_event(hd, p);
      same(p, ramp(6, 8'h10), "long IBI payload");
      request(2, I3C_REQ_IBI, {}, r);
      host_event(hd, p);
      expect_eq(p.size(), 0, "IBI without payload");
      // Both at once
      fork
        request(1, I3C_REQ_IBI, q(1, 8'h01), r);
        request(0, I3C_REQ_IBI, q(1, 8'h00), r2);
      join
      host_event(hd, p);
      expect_eq(hd[7:1], da[0], "lower address first");
      host_event(hd, p);
      expect_eq(hd[7:1], da[1], "higher address second");
      // IBI against commands of the host, with and without 7'h7E
      for (int i = 0; i < 2; i++) begin
        fork
          request(0, I3C_REQ_IBI, q(2, 8'h33, 8'(i)), r, 1);
          begin
            #300ns;
            wr(da[1], q(2, 8'(i), 8'h70), 1, i[0]);
          end
        join
        expect_true(r.acked, "IBI during a command");
        expect_eq(status, R_OK, "command after the IBI");
        host_event(hd, p);
        same(p, q(2, 8'h33, 8'(i)), "payload during a command");
      end
      // Payload cut by the controller
      h.ibi_max = 2;
      request(1, I3C_REQ_IBI, ramp(6, 8'h50), r);
      host_event(hd, p);
      same(p, ramp(2, 8'h50), "limited payload");
      h.ibi_max = 255;
      // Refused, later accepted
      h.ibi_accept[da[0]] = 0;
      fork
        request(0, I3C_REQ_IBI, q(1, 8'h44), r);
        begin
          #6us;
          h.ibi_accept[da[0]] = 1;
        end
      join
      expect_true(r.acked && r.attempts > 1, "IBI retried after a NACK");
      host_event(hd, p);
      expect_eq(h.q.ibi_q.size(), 0, "refused IBIs reported to the host");
      ccc_w(CCC_DISEC_D, da[0], q(1, 8'h01));
      request(0, I3C_REQ_IBI, q(1, 8'h55), r);
      expect_true(r.refused, "IBI after DISEC");
      ccc_w(CCC_ENEC_D, da[0], q(1, 8'h01));
      // Hot-join: refused, accepted on an idle bus, accepted during a command
      ccc_b(CCC_RSTDAA_B);
      h.hj_accept = 0;
      cfg.tgt[1].req_retry_max = 1;
      request(1, I3C_REQ_HOT_JOIN, {}, r);
      expect_true(!r.acked, "hot-join refused");
      cfg.tgt[1].req_retry_max = 16;
      h.hj_accept = 1;
      request(1, I3C_REQ_HOT_JOIN, {}, r);
      expect_true(r.acked, "hot-join accepted");
      host_event(hd, p);
      expect_eq(hd, {I3C_HJ_ADDR, 1'b0}, "hot-join header");
      ccc_b(CCC_RSTDAA_B);
      fork
        request(2, I3C_REQ_HOT_JOIN, {}, r, 1);
        begin
          #300ns;
          ccc_b(CCC_ENTAS0_B);
        end
      join
      expect_true(r.acked, "hot-join during a command");
      expect_eq(status, R_OK, "command after the hot-join");
      host_event(hd, p);
      expect_eq(hd, {I3C_HJ_ADDR, 1'b0}, "header of the hot-join during a command");
      init_bus();
      expect_eq(h.ibi_lost, 0, "requests lost by the host stream");
    endtask
  endclass

  class i3c_ctl_pattern_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_pattern_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      init_bus();
      ccc_b(CCC_ENTHDR0);
      expect_true(st[0].in_hdr, "HDR mode entered");
      simple(2);
      expect_true(!st[0].in_hdr && st[0].hdr_exits == 1, "HDR mode left");
      rd(da[0], 1);
      expect_eq(status, R_OK, "read after HDR exit");
      // RSTACT and pattern in one frame, then a pattern alone
      ccc_b(CCC_RSTACT_B, q(1, 8'h00), 0);
      simple(3);
      expect_eq(st[0].periph_resets + st[0].chip_resets, 0, "reset refused by RSTACT 0");
      ccc_b(CCC_RSTACT_B, q(1, 8'h02), 0);
      simple(3);
      expect_eq(st[0].chip_resets, 1, "whole target reset");
      init_bus();
      simple(3);
      expect_eq(st[0].periph_resets, 1, "default reset");
      rd(da[0], 1);
      expect_eq(status, R_OK, "read after a peripheral reset");
    endtask
  endclass

  class i3c_ctl_random_test extends i3c_ctl_base_test;
    `uvm_component_utils(i3c_ctl_random_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    virtual task body();
      int unsigned n = 250, asked = 0;
      bit stop_req = 0;
      void'($value$plusargs("I3C_ITEMS=%d", n));
      init_bus();
      h.stall_percent = 20;
      cfg.tgt[1].nack_percent = 5;
      fork
        begin
          for (int i = 0; i < n; i++) begin
            one();
            if (i % 50 == 49) `uvm_info("CTL", $sformatf("%0d commands done", i + 1), UVM_LOW)
          end
          stop_req = 1;
        end
        for (int i = 0; i < 3; i++) begin
          automatic int k = i;
          fork
            while (!stop_req) begin
              i3c_target_req r;
              #($urandom_range(60, 5) * 1us);
              if (!stop_req) begin
                request(k, I3C_REQ_IBI, ramp($urandom_range(5, 1), 8'($urandom)), r, 1'($urandom));
                if (r.acked) asked++;
              end
            end
          join_none
        end
      join
      repeat (6) begin
        #3us;
        ccc_b(CCC_ENTAS0_B);  // a START for passive requests
      end
      #5us;
      begin
        int unsigned got = 0;
        bit [7:0]    hd;
        i3c_byte_q   p;
        i3c_bus_seg  s;
        // Every acknowledged IBI on the bus, in order, with its payload
        while (ibis.try_get(
            s
        )) begin
          if (s.kind != I3C_SEG_IBI || !s.ack) continue;
          host_event(hd, p);
          expect_eq(hd, {s.addr, 1'b1}, "IBI header at the host");
          same(p, s.data, "IBI payload at the host");
          got++;
        end
        expect_eq(h.q.ibi_q.size(), 0, "surplus words in the host stream");
        expect_eq(got, asked, "IBIs at the host");
        `uvm_info("CTL", $sformatf("%0d commands, %0d IBIs", n, got), UVM_LOW)
      end
    endtask

    task one();
      bit [6:0] a = da[$urandom_range(2)];
      int       k = $urandom_range(99);
      int       l = $urandom_range(12, 1);
      if (k < 35) wr(a, rnd(l + 1), 1, 1'($urandom));
      else if (k < 70) reg_rd(a, 8'($urandom), l);
      else if (k < 82) begin
        bit [7:0] c[4] = '{CCC_GETPID, CCC_GETBCR, CCC_GETDCR, CCC_GETSTATUS};
        ccc_r(c[$urandom_range(3)], a, 6);
      end else if (k < 90) begin  // several segments per frame
        wr(a, rnd(l), 0);
        if (status == R_OK) wr(da[$urandom_range(2)], rnd(l), 0, 0);
        if (status == R_OK) rd(da[$urandom_range(2)], l, 1, 0);
      end else if (k < 95) wr(7'h29, rnd(4), 1, 1'($urandom), 1);
      else reg_rd(7'h29, 8'($urandom), 3, 1, 1'($urandom));
      if ($urandom_range(3) == 0) #($urandom_range(3000) * 1ns);
    endtask

    function i3c_byte_q rnd(int n);
      i3c_byte_q r;
      repeat (n) r.push_back(8'($urandom));
      return r;
    endfunction
  endclass
endpackage
