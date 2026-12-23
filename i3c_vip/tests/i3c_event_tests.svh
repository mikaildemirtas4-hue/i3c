//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_event_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of In-Band Interrupt and Hot-Join.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_ibi_test extends i3c_base_test;
  i3c_event_info seen[$];
  uvm_tlm_analysis_fifo #(i3c_event_info) fifo;
  `uvm_component_utils(i3c_ibi_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    fifo = new("fifo", this);
  endfunction
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.ctl.drv.event_ap.connect(fifo.analysis_export);
  endfunction

  virtual task body();
    i3c_target_req r, r2;
    i3c_event_info e;
    i3c_byte_q     d;
    covers("050");
    covers("051");
    covers("052");
    covers("053");
    covers("054");
    covers("056");
    init_bus();
    // Mandatory byte only
    ibi(0, b1(8'hA0), r);
    expect_true(r.acked, "IBI acknowledged");
    fifo.get(e);
    expect_eq(e.addr, da[0], "IBI address");
    expect_eq(e.payload.size(), 1, "IBI payload size");
    expect_eq(e.payload[0], 8'hA0, "mandatory byte");
    // Longer payload, then one without payload
    ibi(1, ramp(5, 8'h10), r);
    fifo.get(e);
    expect_eq(e.payload.size(), 5, "long IBI payload");
    expect_eq(e.payload[4], 8'h14, "last payload byte");
    ibi(2, {}, r);
    fifo.get(e);
    expect_eq(e.payload.size(), 0, "IBI without payload");
    // Payload limit of SETMRL
    c.ccc_set(CCC_SETMRL_D, da[1], b3(8'h01, 8'h00, 8'h02));
    ibi(1, ramp(5, 8'h20), r);
    fifo.get(e);
    expect_eq(e.payload.size(), 2, "IBI payload under the limit");
    // Two targets at once: the lower address goes first
    fork
      ibi(1, b1(8'h01), r);
      ibi(0, b1(8'h00), r2);
    join
    fifo.get(e);
    expect_eq(e.addr, da[0], "first of two IBIs");
    fifo.get(e);
    expect_eq(e.addr, da[1], "second of two IBIs");
    // The request joins an arbitration opened by the controller
    fork
      ibi(0, b1(8'h33), r, 1);
      begin
        #200ns;
        c.priv_write(da[1], b2(8'h07, 8'h70));
      end
    join
    expect_true(r.acked, "IBI during a controller START");
    expect_eq(c.it.events.size(), 1, "events in the item");
    expect_eq(app[1].mem[7], 8'h70, "write completed after the IBI");
    fifo.get(e);
    // Refused, then accepted
    cfg.ctl.ibi_accept = 0;
    fork
      ibi(0, b1(8'h44), r);
      begin
        #5us;
        cfg.ctl.ibi_accept = 1;
      end
    join
    expect_true(r.acked && r.attempts > 1, "IBI retried after a NACK");
    while (fifo.try_get(e)) seen.push_back(e);
    expect_true(seen.size() > 1 && !seen[0].acked && seen[seen.size()-1].acked, "NACK then ACK");
    // Retry limit
    cfg.ctl.ibi_accept = 0;
    cfg.tgt[0].req_retry_max = 3;
    ibi(0, b1(8'h45), r);
    expect_true(!r.acked && r.attempts == 3, "IBI gives up");
    cfg.ctl.ibi_accept = 1;
    while (fifo.try_get(
        e
    )) begin
    end
    // Disabled
    c.ccc_set(CCC_DISEC_D, da[0], b1(8'h01));
    ibi(0, b1(8'h55), r);
    expect_true(r.refused, "IBI refused after DISEC");
    expect_eq(fifo.used(), 0, "no IBI on the bus");
    c.ccc_set(CCC_ENEC_D, da[0], b1(8'h01));
    ibi(0, b1(8'h56), r);
    expect_true(r.acked, "IBI after ENEC");
    // Pending interrupt is visible in GETSTATUS
    fork
      ibi(0, b1(8'h57), r, 1);
      begin
        #100ns;
        void'(c.make(I3C_OP_PRIVATE));
        c.it.segs.push_back(i3c_seg::wr(da[1], b1(8'h00)));
        c.send();
      end
    join
  endtask
endclass

class i3c_hotjoin_test extends i3c_base_test;
  `uvm_component_utils(i3c_hotjoin_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_target_req r;
    covers("055");
    covers("056");
    // A device that is already addressed must not ask
    init_bus();
    hot_join(0, r);
    expect_true(r.refused, "hot-join of an addressed device");
    c.ccc_broadcast(CCC_RSTDAA_B);
    hot_join(1, r);  // waits for bus idle
    expect_true(r.acked, "hot-join acknowledged");
    c.entdaa();
    expect_eq(c.it.daa_found.size(), 3, "devices after hot-join");
    // Joins a frame of the controller
    c.ccc_broadcast(CCC_RSTDAA_B);
    fork
      hot_join(2, r, 1);
      begin
        #100ns;
        c.simple(I3C_OP_BUS_CHECK);
      end
    join
    expect_true(r.acked && r.attempts == 1, "passive hot-join");
    // Refused by the controller
    cfg.ctl.hj_accept = 0;
    cfg.tgt[1].req_retry_max = 2;
    hot_join(1, r);
    expect_true(!r.acked && r.attempts == 2, "hot-join given up");
    // Disabled on the bus
    c.ccc_broadcast(CCC_DISEC_B, b1(8'h08));
    hot_join(1, r);
    expect_true(r.refused, "hot-join refused after DISEC");
  endtask
endclass
