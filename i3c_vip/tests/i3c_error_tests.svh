//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_error_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of target error detection and recovery (TE0 to TE5),
//                HDR exit and target reset.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_error_test extends i3c_base_test;
  `uvm_component_utils(i3c_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task alive(string after);
    i3c_byte_q d;
    c.ccc_get(CCC_GETBCR, da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_OK, {"target alive after ", after});
  endtask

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
    covers("060");
    covers("061");
    covers("062");
    covers("063");
    covers("064");
    covers("065");
    covers("066");
    init_bus();
    // TE0: every single-bit error of 7'h7E/W
    chk.expect_violation(I3C_FRM_RESERVED_HEADER, 8);
    foreach (bad[i]) begin
      void'(c.make(I3C_OP_CCC_BCAST));
      c.it.ccc = CCC_ENTAS0_B;
      c.it.err_bcast_en = 1;
      c.it.err_bcast_hdr = bad[i];
      c.send();
      expect_eq(c.it.status, I3C_ST_BCAST_NACK, "corrupted broadcast header");
      expect_true(st[0].in_hdr, "target waits for HDR exit");
      expect_eq(st[0].te_count[0], i + 1, "TE0 count");
      if (i == 0) begin
        // Deaf until HDR exit
        chk.expect_violation(I3C_FRM_BCAST_NACK, 1);
        c.priv_read(da[0], 1, d);
        expect_eq(c.it.status, I3C_ST_BCAST_NACK, "target ignores the bus");
      end
      c.simple(I3C_OP_HDR_EXIT);
      alive("TE0");
    end
    // TE1: parity of the CCC code
    chk.expect_violation(I3C_CCC_CODE_PARITY, 1);
    void'(c.make(I3C_OP_CCC_BCAST));
    c.it.ccc = CCC_RSTDAA_B;
    c.it.err_ccc_parity = 1;
    c.send();
    expect_eq(st[0].te_count[1], 1, "TE1 count");
    expect_true(st[0].da_valid, "corrupted RSTDAA not executed");
    c.simple(I3C_OP_HDR_EXIT);
    alive("TE1");
    // TE2: parity of write data and of CCC data
    chk.expect_violation(I3C_FRM_WR_PARITY, 1);
    c.ccc_get(CCC_GETSTATUS, da[0], 2, d);  // clears old errors
    void'(c.make(I3C_OP_PRIVATE));
    c.it.segs.push_back(i3c_seg::wr(da[0], ramp(5, 8'h60)));
    c.it.segs[0].err_parity_idx = 2;
    c.send();
    expect_eq(st[0].te_count[2], 1, "TE2 count");
    expect_true(app[0].mem.exists(8'h60) && !app[0].mem.exists(8'h61),
                "bytes after the error dropped");
    c.ccc_get(CCC_GETSTATUS, da[0], 2, d);
    expect_eq(d[1][5], 1, "protocol error in GETSTATUS");
    c.ccc_get(CCC_GETSTATUS, da[0], 2, d);
    expect_eq(d[1][5], 0, "protocol error cleared by GETSTATUS");
    chk.expect_violation(I3C_CCC_DATA_PARITY, 2);
    void'(c.make(I3C_OP_CCC_BCAST));
    c.it.ccc = CCC_SETMWL_B;
    c.it.ccc_data = b2(8'h00, 8'h11);
    c.it.err_def_parity = 1;
    c.send();
    expect_eq(st[0].mwl, 16'd256, "corrupted SETMWL not executed");
    void'(c.make(I3C_OP_CCC_DIRECT));
    c.it.ccc = CCC_SETMWL_D;
    c.it.segs.push_back(i3c_seg::wr(da[0], b2(8'h00, 8'h11)));
    c.it.segs[0].err_parity_idx = 1;
    c.send();
    expect_eq(st[0].mwl, 16'd256, "corrupted direct SETMWL not executed");
    // TE5: read bit on a SET command, write bit on a GET command
    chk.expect_violation(I3C_CCC_DIRECTION, 2);
    c.ccc_get(CCC_SETMWL_D, da[0], 2, d);
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "SET with read bit");
    c.ccc_set(CCC_GETPID, da[0], b1(8'h00));
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "GET with write bit");
    expect_eq(st[0].te_count[5], 2, "TE5 count");
    alive("TE5");
    // TE3 and TE4 during address assignment
    c.ccc_broadcast(CCC_RSTDAA_B);
    chk.expect_violation(I3C_DAA_PARITY, 1);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.err_daa_parity_round = 1;
    c.send();
    expect_eq(c.it.daa_found.size(), 3, "all devices after a TE3 retry");
    expect_eq(st[2].te_count[3], 1, "TE3 count");
    c.ccc_broadcast(CCC_RSTDAA_B);
    chk.expect_violation(I3C_DAA_HEADER, 1);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.err_daa_hdr_round = 1;
    c.send();
    expect_eq(c.it.status, I3C_ST_DAA_ERROR, "status after a wrong header");
    expect_eq(st[0].te_count[4], 1, "TE4 count");
    init_bus();
    alive("TE4");
    // Only STOP ends the assignment: the targets take part in the next round
    c.ccc_broadcast(CCC_RSTDAA_B);
    chk.expect_violation(I3C_DAA_HEADER, 1);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.err_daa_hdr_round = 1;
    c.it.err_daa_continue  = 1;
    c.send();
    expect_eq(c.it.daa_found.size(), 3, "devices after a wrong header and Sr");
    expect_eq(st[0].te_count[4], 2, "TE4 count of a device that waits for its address");
  endtask
endclass

class i3c_reset_test extends i3c_base_test;
  `uvm_component_utils(i3c_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q     d;
    i3c_target_req r;
    covers("066");
    covers("067");
    covers("068");
    covers("087");
    init_bus();
    // Targets without HDR support ignore everything between ENTHDR and exit
    c.ccc_broadcast(CCC_ENTHDR0);
    expect_true(st[0].in_hdr && st[1].in_hdr, "HDR mode entered");
    c.simple(I3C_OP_HDR_EXIT);
    expect_true(!st[0].in_hdr && st[0].hdr_exits == 1, "HDR mode left");
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_OK, "read after HDR exit");
    // Exit pattern in SDR mode is harmless
    c.simple(I3C_OP_HDR_EXIT);
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_OK, "read after an extra exit pattern");
    // Reset pattern: refused by RSTACT 0, peripheral, whole target
    c.target_reset(8'h00);
    expect_eq(st[0].periph_resets + st[0].chip_resets, 0, "no reset requested");
    c.target_reset(8'h01);
    expect_eq(st[0].periph_resets, 1, "peripheral reset");
    expect_true(st[0].da_valid, "address kept");
    c.target_reset(8'h02);
    expect_eq(st[0].chip_resets, 1, "whole target reset");
    expect_true(!st[0].da_valid, "address lost");
    // Escalation: the second default reset is a whole target reset
    expect_true(env.mon.bus_table.get_da(da[0]) == null, "monitor dropped the address");
    expect_true(cfg.ctl.table_h.get_da(da[0]) == null, "controller dropped the address");
    init_bus();
    // Limits survive a peripheral reset and not a whole reset; the scoreboard
    // must follow both
    c.ccc_broadcast(CCC_SETMWL_B, b2(8'h00, 8'h30));
    c.target_reset(8'h01);
    c.ccc_get(CCC_GETMWL, da[0], 2, d);
    expect_eq(d[1], 8'h30, "MWL after a peripheral reset");
    c.ccc_broadcast(CCC_DISEC_B, b1(8'h01));
    c.target_reset(8'h02);
    init_bus();
    c.ccc_get(CCC_GETMWL, da[0], 2, d);
    expect_eq({d[0], d[1]}, 16'h0100, "MWL after a whole reset");
    // The checker has to forget the shorter limit and DISEC as well
    d.delete();
    repeat (64) d.push_back(8'($urandom));
    c.priv_write(da[0], d);
    expect_eq(c.it.status, I3C_ST_OK, "64 byte write after a whole reset");
    ibi(0, b1(8'hA5), r);
    expect_true(r.acked, "IBI after a whole reset");
    c.simple(I3C_OP_TARGET_RESET);
    expect_eq(st[1].periph_resets, 3, "first default reset");
    c.simple(I3C_OP_TARGET_RESET);
    expect_eq(st[1].chip_resets, 3, "escalated reset");
    // GETSTATUS in between cancels the escalation, for that device only
    init_bus();
    c.simple(I3C_OP_TARGET_RESET);
    c.ccc_get(CCC_GETSTATUS, da[0], 2, d);
    c.simple(I3C_OP_TARGET_RESET);
    expect_eq(st[0].chip_resets, 3, "no escalation after GETSTATUS");
    expect_eq(st[1].chip_resets, 4, "escalation of the other device");
    expect_true(env.mon.bus_table.get_da(da[0]) != null && env.mon.bus_table.get_da(da[1]) == null,
                "monitor follows the escalation");
    // Asynchronous reset pin in the middle of a read. The torn frame is no
    // subject for a comparison.
    init_bus();
    env.sb.enabled = 0;
    chk.set_enable(I3C_TIM_SETUP, 0);  // SDA moves with the reset
    fork
      c.priv_read(da[0], 20, d);
      begin
        #5us;
        reset_request = 1;
      end
    join
    chk.set_enable(I3C_TIM_SETUP, 1);
    expect_true(!st[0].da_valid, "address lost at pin reset");
    for (int i = 0; i < 3; i++) env.device_was_reset(cfg.tgt[i].dev);
    #1us;
    env.sb.enabled = 1;
    init_bus();
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_OK, "read after pin reset");
  endtask
endclass
