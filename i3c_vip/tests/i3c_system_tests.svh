//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_system_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Constrained-random traffic, register model and passive
//                mode.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_random_test extends i3c_base_test;
  `uvm_component_utils(i3c_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_random_traffic_seq s = i3c_random_traffic_seq::type_id::create("s");
    bit stop_req = 0;
    int unsigned n = 300;
    covers("088");
    covers("085");
    void'($value$plusargs("I3C_ITEMS=%d", n));
    init_bus();
    chk.set_severity(I3C_LEN_MWL, UVM_INFO);
    s.n_items = n;
    for (int i = 0; i < 3; i++) s.da.push_back(da[i]);
    s.i2c_sa.push_back(7'h29);
    cfg.tgt[1].nack_percent = 10;
    fork
      begin
        s.start(env.ctl.sqr);
        stop_req = 1;
      end
      for (int i = 0; i < 3; i++) begin
        automatic int k = i;
        fork
          while (!stop_req) begin
            i3c_target_req r;
            #(($urandom_range(60, 5)) * 1us);
            if (!stop_req) ibi(k, ramp($urandom_range(6, 1), 8'($urandom)), r, 1'($urandom));
          end
        join_none
      end
    join
    // Passive requests need a START to finish
    repeat (4) begin
      #3us;
      c.simple(I3C_OP_BUS_CHECK);
    end
  endtask
endclass

class i3c_demo_reg extends uvm_reg;
  uvm_reg_field f;
  `uvm_object_utils(i3c_demo_reg)
  function new(string name = "i3c_demo_reg");
    super.new(name, 16, UVM_NO_COVERAGE);
  endfunction
  virtual function void build();
    f = uvm_reg_field::type_id::create("f");
    f.configure(this, 16, 0, "RW", 0, 16'h0000, 1, 1, 1);
  endfunction
endclass

class i3c_demo_block extends uvm_reg_block;
  i3c_demo_reg r[4];
  `uvm_object_utils(i3c_demo_block)
  function new(string name = "i3c_demo_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction
  virtual function void build();
    default_map = create_map("map", 0, 2, UVM_LITTLE_ENDIAN, 1);
    foreach (r[i]) begin
      r[i] = i3c_demo_reg::type_id::create($sformatf("r%0d", i));
      r[i].configure(this);
      r[i].build();
      default_map.add_reg(r[i], uvm_reg_addr_t'(8'h80 + 2 * i), "RW");
    end
    lock_model();
  endfunction
endclass

class i3c_ral_test extends i3c_base_test;
  i3c_demo_block  rm;
  i3c_reg_adapter ad;
  `uvm_component_utils(i3c_ral_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    rm = i3c_demo_block::type_id::create("rm");
    rm.build();
    ad = i3c_reg_adapter::type_id::create("ad");
    rm.default_map.set_sequencer(env.ctl.sqr, ad);
    rm.default_map.set_auto_predict(1);
  endfunction
  virtual task body();
    uvm_status_e   s;
    uvm_reg_data_t v;
    covers("086");
    init_bus();
    ad.addr = da[1];
    foreach (rm.r[i]) begin
      rm.r[i].write(s, 16'h1234 + 16'(i));
      expect_eq(s, UVM_IS_OK, "register write status");
    end
    foreach (rm.r[i]) begin
      rm.r[i].read(s, v);
      expect_eq(v, 16'h1234 + 16'(i), "register read");
      rm.r[i].mirror(s, UVM_CHECK);
    end
    expect_eq(app[1].mem[8'h80], 8'h34, "low byte first");
    ad.addr    = 7'h29;  // same map over I2C
    ad.use_i2c = 1;
    ad.use_7e  = 0;
    rm.r[0].write(s, 16'hCAFE);
    rm.r[0].read(s, v);
    expect_eq(v, 16'hCAFE, "register over I2C");
    ad.addr = 7'h2A;
    rm.r[0].write(s, 16'h0000);
    expect_eq(s, UVM_NOT_OK, "register status for an absent device");
  endtask
endclass

// Passive use: monitor, checker and coverage without any active agent data
class i3c_passive_test extends i3c_base_test;
  int unsigned n = 0;
  uvm_tlm_analysis_fifo #(i3c_bus_seg) fifo;
  `uvm_component_utils(i3c_passive_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual function void configure();
    cfg.has_scoreboard = 0;
    cfg.known.delete();  // the monitor learns the bus by itself
  endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    fifo = new("fifo", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.mon.ap.connect(fifo.analysis_export);
  endfunction
  virtual task body();
    i3c_bus_seg    s;
    i3c_byte_q     d;
    i3c_target_req r;
    covers("003");
    covers("005");
    init_bus();
    foreach (st[i])
      if (i < 3) begin
        expect_true(env.mon.bus_table.get_da(da[i]) != null, "address learnt from ENTDAA");
        expect_eq(env.mon.bus_table.get_da(da[i]).pid, cfg.tgt[i].dev.pid,
                  "identity learnt from ENTDAA");
      end
    while (fifo.try_get(
        s
    )) begin
    end
    c.priv_write(da[0], b2(8'h01, 8'h02));
    ibi(0, b1(8'h5C), r);
    c.i2c_write(7'h29, b1(8'h03));
    #100ns;
    fifo.get(s);
    expect_eq(s.kind, I3C_SEG_BCAST, "first segment");
    fifo.get(s);
    expect_eq(s.kind, I3C_SEG_PRIVATE, "second segment");
    expect_eq({s.data[0], s.data[1]}, 16'h0102, "monitored data");
    expect_true(s.ended_by_stop && !s.after_start, "monitored boundaries");
    fifo.get(s);
    expect_eq(s.kind, I3C_SEG_IBI, "third segment");
    expect_eq(s.data[0], 8'h5C, "monitored mandatory byte");
    fifo.get(s);
    expect_eq(s.kind, I3C_SEG_BCAST, "broadcast after the IBI");
    fifo.get(s);
    expect_eq(s.kind, I3C_SEG_I2C, "I2C segment");
  endtask
endclass

// The constraints of the sequences. Needs a simulator with a constraint solver.
class i3c_constraint_test extends i3c_base_test;
  `uvm_component_utils(i3c_constraint_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_private_write_seq w = i3c_private_write_seq::type_id::create("w");
    i3c_private_read_seq  r = i3c_private_read_seq::type_id::create("r");
    bit [32:1] w_len, r_len;
    covers("089");
    init_bus();
    for (int i = 0; i < 100; i++) begin
      w.data.delete();
      expect_true(w.randomize() with {addr inside {da[0], da[1], da[2]};} != 0, "randomize write");
      expect_true(w.len inside {[1 : 32]} && w.use_7e, "constraints of the write");
      expect_true(w.addr inside {da[0], da[1], da[2]}, "inline constraint of the write");
      w_len[w.len] = 1;
      w.start(env.ctl.sqr);
      expect_eq(w.it.status, I3C_ST_OK, "random write");
      expect_true(r.randomize() with {addr == da[0];} != 0, "randomize read");
      expect_true(r.len inside {[1 : 32]} && r.addr == da[0], "constraints of the read");
      r_len[r.len] = 1;
      r.start(env.ctl.sqr);
      expect_eq(r.it.status, I3C_ST_OK, "random read");
    end
    expect_true($countones(w_len) > 16 && $countones(r_len) > 16, "spread of the lengths");
    // A soft constraint gives way
    expect_true(w.randomize() with {use_7e == 0;} != 0 && !w.use_7e, "soft constraint overridden");
  endtask
endclass
