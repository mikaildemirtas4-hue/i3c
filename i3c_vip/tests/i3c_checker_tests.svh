//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_checker_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of the checker and the scoreboard. Every rule has to
//                report a seeded violation.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_checker_timing_test extends i3c_base_test;
  `uvm_component_utils(i3c_checker_timing_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    i3c_timing t;
    covers("070");
    covers("073");
    init_bus();
    chk.expect_violation(I3C_TIM_SCL_LOW, 0);
    chk.expect_violation(I3C_TIM_SCL_PERIOD, 0);
    fresh(t);
    t.pp_low  = 20ns;
    t.pp_high = 45ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_SCL_HIGH, 0);
    fresh(t);
    t.pp_high = 20ns;
    t.pp_low  = 60ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_OD_LOW, 0);
    fresh(t);
    t.od_low = 150ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_SETUP, 0);
    fresh(t);
    t.ctl_hold = 38ns;
    c.priv_write(da[0], b2(0, 8'h55));
    chk.expect_violation(I3C_TIM_CAS, 0);
    fresh(t);
    t.cas  = 20ns;
    t.casr = 20ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_CBP, 1);
    fresh(t);
    t.cbp = 10ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_CBSR, 0);
    fresh(t);
    t.cbsr = 10ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_BUF, 1);
    fresh(t);
    t.buf_free = 20ns;
    c.priv_write(da[0], b2(0, 1));
    chk.expect_violation(I3C_TIM_I2C_LOW, 0);
    fresh(t);
    t.i2c_low = 900ns;
    c.i2c_write(7'h29, b2(0, 1));
    chk.expect_violation(I3C_TIM_I2C_HIGH, 0);
    fresh(t);
    t.i2c_high = 400ns;
    c.i2c_write(7'h29, b2(0, 1));
    chk.expect_violation(I3C_TIM_I2C_SETUP, 0);
    fresh(t);
    t.i2c_hold = 1270ns;
    c.i2c_write(7'h29, b2(0, 8'h55));
    fresh(t);
    c.priv_read(da[0], 1, d);
  endtask
  function void fresh(output i3c_timing t);
    t = new("t");
    cfg.ctl.timing = t;
  endfunction
endclass

class i3c_checker_protocol_test extends i3c_base_test;
  `uvm_component_utils(i3c_checker_protocol_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual function void configure();
    cfg.has_scoreboard = 0;  // both views disagree on purpose
  endfunction

  virtual task body();
    i3c_byte_q     d;
    i3c_target_req r;
    i3c_device_cfg k;
    covers("071");
    covers("072");
    covers("073");
    init_bus();
    // STOP in the middle of a byte
    chk.expect_violation(I3C_FRM_INCOMPLETE_BYTE, 1);
    truncated_frame();
    chk.expect_violation(I3C_CCC_LENGTH, 1);
    c.ccc_broadcast(CCC_SETMWL_B, b1(8'h01));
    chk.expect_violation(I3C_CCC_UNKNOWN, 1);
    c.ccc_broadcast(8'h1F);
    // Limits
    chk.expect_violation(I3C_LEN_MWL, 1);
    c.ccc_set(CCC_SETMWL_D, da[0], b2(8'h00, 8'h08));
    c.priv_write(da[0], ramp(9));
    chk.expect_violation(I3C_LEN_MRL, 1);
    c.ccc_set(CCC_SETMRL_D, da[0], b3(8'h00, 8'h08, 8'h02));
    st[0].mrl = 16'd100;
    c.priv_read(da[0], 9, d);
    chk.expect_violation(I3C_IBI_TOO_LONG, 1);
    st[0].ibi_max = 8'd0;
    ibi(0, ramp(4), r);
    // Requests that are switched off
    chk.expect_violation(I3C_IBI_DISABLED, 1);
    c.ccc_set(CCC_DISEC_D, da[0], b1(8'h01));
    st[0].ibi_en = 1;
    ibi(0, b1(0), r);
    c.ccc_set(CCC_ENEC_D, da[0], b1(8'h01));
    // The controller does not know about the mandatory byte
    chk.expect_violation(I3C_IBI_NO_MDB, 1);
    k = new("k");
    k.bcr = 8'h02;
    cfg.ctl.table_h.by_da[da[0]] = k;
    cfg.tgt[0].err_ibi_without_mdb = 1;
    ibi(0, b1(0), r);
    cfg.ctl.table_h.by_da[da[0]]   = cfg.tgt[0].dev;
    cfg.tgt[0].err_ibi_without_mdb = 0;
    // The monitor believes that device 2 cannot raise IBIs
    chk.expect_violation(I3C_IBI_NOT_CAPABLE, 1);
    k = new("k");
    k.bcr = 8'h00;
    env.mon.bus_table.by_da[da[2]] = k;
    ibi(2, {}, r);
    env.mon.bus_table.by_da[da[2]] = cfg.tgt[2].dev;
    // Same address twice, then both answer a read
    chk.expect_violation(I3C_DAA_DUPLICATE, 1);
    c.ccc_set(CCC_SETNEWDA, da[2], b1({da[0], 1'b0}));
    app[0].mem[0] = 8'hF0;
    app[2].mem[0] = 8'h0F;
    chk.expect_violation(I3C_BUS_CONTENTION, 0);
    c.reg_read(da[0], b1(0), 2, d);
    // Address assignment
    c.ccc_broadcast(CCC_RSTDAA_B);
    chk.expect_violation(I3C_DAA_RESERVED, 1);
    chk.expect_violation(I3C_DAA_NACK, 1);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.daa_addrs.push_back(7'h7B);
    cfg.tgt[2].err_nack_da = 1;  // second in arbitration
    c.send();
    expect_eq(c.it.status, I3C_ST_DAA_ERROR, "status after a refused address");
    cfg.tgt[2].err_nack_da = 0;
    chk.expect_violation(I3C_HJ_DISABLED, 1);
    c.ccc_broadcast(CCC_DISEC_B, b1(8'h08));
    st[0].hj_en = 1;
    hot_join(0, r);
    c.ccc_broadcast(CCC_ENEC_B, b1(8'h08));
    // A disabled rule stays silent, a downgraded one is no error
    chk.set_enable(I3C_CCC_LENGTH, 0);
    c.ccc_broadcast(CCC_SETMWL_B, b1(8'h01));
    chk.set_enable(I3C_CCC_LENGTH, 1);
    chk.set_severity(I3C_CCC_LENGTH, UVM_INFO);
    c.ccc_broadcast(CCC_SETMWL_B, b1(8'h01));
    expect_eq(chk.failed[I3C_CCC_LENGTH], 2, "violations counted while enabled");
  endtask

  // An open frame, five bits and a Repeated START, driven on the controller pins
  task truncated_frame();
    virtual i3c_if v = cfg.ctl.vif;
    void'(c.make(I3C_OP_PRIVATE));
    c.it.no_stop = 1;
    c.it.segs.push_back(i3c_seg::wr(da[0], b1(8'h00)));
    c.send();
    for (int i = 0; i < 5; i++) begin
      #20ns;
      v.sda_drive(i[0]);
      #40ns;
      v.scl_drive(1);
      #40ns;
      v.scl_drive(0);
    end
    #20ns;
    v.sda_drive(1);
    #40ns;
    v.scl_drive(1);
    #40ns;
    v.sda_drive(0);
    #40ns;
    v.scl_drive(0);
    c.simple(I3C_OP_BUS_CHECK);
  endtask
endclass

// The scoreboard must see wrong device answers
class i3c_scoreboard_test extends i3c_base_test;
  `uvm_component_utils(i3c_scoreboard_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    i3c_device_cfg truth;
    covers("073");
    covers("080");
    covers("081");
    covers("082");
    init_bus();
    expect_error("I3C_SB_MEM", 1);
    c.priv_write(da[0], b2(8'h10, 8'h42));
    cfg.tgt[0].err_corrupt_read = 1;
    c.reg_read(da[0], b1(8'h10), 1, d);
    expect_eq(d[0], 8'h43, "corrupted byte");
    cfg.tgt[0].err_corrupt_read = 0;
    // The model answers with another MWL than the one that was set
    expect_error("I3C_SB_ID", 1);
    c.ccc_set(CCC_SETMWL_D, da[0], b2(8'h00, 8'h20));
    st[0].mwl = 16'h0021;
    c.ccc_get(CCC_GETMWL, da[0], 2, d);
    // One view loses a segment: the target model answers a foreign address,
    // which the monitor cannot attribute to it
    expect_error("I3C_SB_TGT", 1);
    cfg.tgt[0].err_ack_foreign_addr = 1;
    cfg.tgt[0].foreign_addr = 7'h35;
    c.priv_write(7'h35, b1(8'h00));
    cfg.tgt[0].err_ack_foreign_addr = 0;
    // An announced violation that does not happen is an error
    expect_error("I3C_EXPECTED", 1);
    chk.expect_violation(I3C_HJ_DISABLED, 1);
    // Tampered controller result
    expect_error("I3C_SB_CTL", 1);
    tampered_item();
  endtask
  task tampered_item();
    i3c_item t = i3c_item::type_id::create("t");
    t.op = I3C_OP_PRIVATE;
    t.segs.push_back(i3c_seg::wr(da[1], b1(8'h99)));
    t.segs[0].ack = 1;
    t.segs[0].n_bytes = 1;
    env.sb.write_i3c_ctl(t);  // an operation that never reached the bus
    c.priv_write(da[1], b1(8'h00));
  endtask
endclass

// Needs a simulator with four-state logic. One data bit is X for the monitor.
class i3c_unknown_test extends i3c_base_test;
  `uvm_component_utils(i3c_unknown_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    logic probe = 1'bx;
    if (!$isunknown(probe)) begin
      `uvm_error("CHECK", "This test needs a simulator with four-state logic")
      return;
    end
    covers("074");
    init_bus();
    chk.expect_violation(I3C_BUS_UNKNOWN, 1);
    fork
      begin
        // Nine address bits, then the fifth bit of the data byte 8'h00
        repeat (13) @(posedge cfg.mon_vif.scl_i);
        @(negedge cfg.mon_vif.scl_i);
        #1ns;
        inject_unknown = 1;
        @(negedge cfg.mon_vif.scl_i);
        #1ns;
        inject_unknown = 0;
      end
      c.priv_write(da[0], b1(8'h00), 0);
    join
    expect_eq(c.it.status, I3C_ST_OK, "write with X at the monitor");
  endtask
endclass
