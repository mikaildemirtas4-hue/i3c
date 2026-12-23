//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_ccc_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of dynamic address assignment and Common Command
//                Codes.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_daa_test extends i3c_base_test;
  `uvm_component_utils(i3c_daa_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    covers("040");
    covers("041");
    covers("042");
    covers("043");
    covers("044");
    covers("045");
    init_bus();
    // Lowest {PID, BCR, DCR} wins each round
    expect_eq(c.it.daa_found[0].pid, 48'h04A5_0000_2001, "first winner");
    expect_eq(c.it.daa_found[1].pid, 48'h04A5_0008_3002, "second winner");
    expect_eq(c.it.daa_found[2].pid, 48'h04A5_0010_1000, "third winner");
    foreach (st[i]) if (i < 3) expect_eq(st[i].da, da[i], "address stored by the target");
    // Nothing left to assign
    c.entdaa();
    expect_eq(c.it.daa_found.size(), 0, "devices left");
    // New address, old one must be silent
    c.ccc_set(CCC_SETNEWDA, da[0], b1({7'h30, 1'b0}));
    c.priv_read(7'h30, 1, d);
    expect_eq(c.it.status, I3C_ST_OK, "read at the new address");
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "read at the old address");
    c.ccc_broadcast(CCC_RSTDAA_B);
    foreach (st[i]) expect_true(!st[i].da_valid, "address dropped by RSTDAA");
    // Static to dynamic, one device
    c.ccc_set(CCC_SETDASA, 7'h50, b1({7'h48, 1'b0}));
    expect_eq(st[0].da, 7'h48, "address given by SETDASA");
    // Static addresses of the others; device 1 has none
    c.ccc_broadcast(CCC_SETAASA);
    expect_eq(st[2].da, 7'h52, "address taken by SETAASA");
    expect_eq(st[0].da, 7'h48, "address kept during SETAASA");
    expect_true(!st[1].da_valid, "device without static address");
    // Automatic allocation for the rest, one round with wrong parity
    chk.expect_violation(I3C_DAA_PARITY, 1);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.err_daa_parity_round = 0;
    c.send();
    expect_eq(c.it.daa_found.size(), 1, "device found after the retry");
    expect_eq(st[1].te_count[3], 1, "TE3 count");
    expect_true(!i3c_addr_is_reserved(st[1].da), "allocated address is legal");
    // Limited number of rounds
    c.ccc_broadcast(CCC_RSTDAA_B);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.daa_max = 2;
    c.send();
    expect_eq(c.it.daa_found.size(), 2, "devices with daa_max = 2");
  endtask
endclass

class i3c_ccc_test extends i3c_base_test;
  `uvm_component_utils(i3c_ccc_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    i3c_identify_seq id = i3c_identify_seq::type_id::create("id");
    covers("030");
    covers("031");
    covers("032");
    covers("033");
    covers("034");
    covers("035");
    covers("081");
    init_bus();
    for (int i = 0; i < 3; i++) begin
      id.addr = da[i];
      id.start(env.ctl.sqr);
      expect_eq(id.pid, cfg.tgt[i].dev.pid, "GETPID");
      expect_eq(id.bcr, cfg.tgt[i].dev.bcr, "GETBCR");
      expect_eq(id.dcr, cfg.tgt[i].dev.dcr, "GETDCR");
      expect_eq(id.mrl, cfg.tgt[i].dev.mrl, "GETMRL");
      expect_eq(id.status, 0, "GETSTATUS");
    end
    // Length limits, broadcast then direct
    c.ccc_broadcast(CCC_SETMWL_B, b2(8'h00, 8'h40));
    c.ccc_broadcast(CCC_SETMRL_B, b3(8'h00, 8'h20, 8'h04));
    c.ccc_get(CCC_GETMWL, da[1], 2, d);
    expect_eq({d[0], d[1]}, 16'h0040, "MWL after broadcast");
    c.ccc_set(CCC_SETMWL_D, da[1], b2(8'h01, 8'h00));
    c.ccc_set(CCC_SETMRL_D, da[1], b3(8'h00, 8'h08, 8'h02));
    c.ccc_get(CCC_GETMWL, da[1], 2, d);
    expect_eq({d[0], d[1]}, 16'h0100, "MWL after direct");
    c.ccc_get(CCC_GETMRL, da[1], 3, d);
    expect_eq({d[0], d[1], d[2]}, 24'h000802, "MRL after direct");
    c.ccc_get(CCC_GETMWL, da[0], 2, d);
    expect_eq({d[0], d[1]}, 16'h0040, "MWL of the other device");
    c.reg_read(da[1], b1(0), 30, d);
    expect_eq(d.size(), 8, "read length under the new MRL");
    // Events and activity states
    c.ccc_broadcast(CCC_DISEC_B, b1(8'h0B));
    expect_true(!st[0].ibi_en && !st[1].hj_en && !st[2].cr_en, "events off");
    c.ccc_broadcast(CCC_ENEC_B, b1(8'h0B));
    c.ccc_set(CCC_DISEC_D, da[2], b1(8'h01));
    expect_true(st[0].ibi_en && !st[2].ibi_en, "direct DISEC reaches one device");
    c.ccc_set(CCC_ENEC_D, da[2], b1(8'h01));
    expect_true(st[2].ibi_en, "direct ENEC");
    for (int i = 3; i >= 0; i--) begin
      c.ccc_broadcast(8'(CCC_ENTAS0_B + i));
      c.ccc_get(CCC_GETSTATUS, da[0], 2, d);
      expect_eq(d[1][7:6], i, "activity state");
    end
    // Capabilities and data speed; device 0 has no speed limit and refuses
    c.ccc_get(CCC_GETCAPS, da[0], 4, d);
    expect_eq(d.size(), 3, "GETCAPS length");
    c.ccc_get(CCC_GETMXDS, da[1], 5, d);
    expect_eq({d[0], d[1], d[2], d[3], d[4]}, 40'h0141050000, "GETMXDS with turnaround");
    c.ccc_get(CCC_GETMXDS, da[0], 5, d);
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "unsupported CCC");
    // Defining byte: set and read back the reset action
    void'(c.make(I3C_OP_CCC_DIRECT));
    c.it.ccc = CCC_RSTACT_D;
    c.it.has_def = 1;
    c.it.def_byte = 8'h02;
    c.it.segs.push_back(i3c_seg::wr(da[1], {}));
    c.send();
    expect_eq(st[1].rstact, 8'h02, "reset action");
    void'(c.make(I3C_OP_CCC_DIRECT));
    c.it.ccc = CCC_RSTACT_D;
    c.it.has_def = 1;
    c.it.def_byte = 8'h82;
    c.it.segs.push_back(i3c_seg::rd(da[1], 1));
    c.send();
    expect_eq(c.it.segs[0].data[0], cfg.tgt[1].dev.rst_time_chip, "reset time");
    expect_true(!st[1].rstact_valid, "reset action dropped at START");
    // One CCC, three targets, then a private transfer in the same frame
    void'(c.make(I3C_OP_CCC_DIRECT));
    c.it.ccc = CCC_GETDCR;
    c.it.no_stop = 1;
    for (int i = 0; i < 3; i++) c.it.segs.push_back(i3c_seg::rd(da[i], 1));
    c.send();
    for (int i = 0; i < 3; i++)
      expect_eq(c.it.segs[i].data[0], cfg.tgt[i].dev.dcr, "GETDCR to several targets");
    c.priv_write(da[0], b2(8'h05, 8'h55), 0);  // the driver inserts 7'h7E
    expect_eq(app[0].mem[5], 8'h55, "private write after a direct CCC");
    // CCC followed by a CCC in one frame
    void'(c.make(I3C_OP_CCC_DIRECT));
    c.it.ccc = CCC_GETBCR;
    c.it.no_stop = 1;
    c.it.segs.push_back(i3c_seg::rd(da[2], 1));
    c.send();
    c.ccc_get(CCC_GETDCR, da[2], 1, d);
    expect_eq(d[0], cfg.tgt[2].dev.dcr, "second CCC of the frame");
  endtask
endclass
