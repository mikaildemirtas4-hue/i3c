//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_controller_driver.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : I3C active controller and I2C controller. Drives SDR
//                transfers, CCCs, ENTDAA and the exit and reset patterns,
//                and serves In-Band Interrupts and Hot-Join requests.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_controller_driver extends uvm_driver #(i3c_item);
  i3c_agent_cfg cfg;
  virtual i3c_if vif;
  uvm_analysis_port #(i3c_item) ap;  // completed operations
  uvm_analysis_port #(i3c_event_info) event_ap;  // IBI and hot-join

  protected mailbox #(i3c_item) work;
  protected event item_finished;
  protected i3c_item cur;
  protected bit sr_done = 0;  // Sr already sent by a read abort
  protected bit in_frame = 0;  // START sent, no STOP yet
  protected bit need_7e = 0;  // direct CCC context is open
  protected bit did_init = 0;  // first 7'h7E sent slowly
  protected realtime t_stop = 0;
  protected bit i2c = 0;  // timing set in use
  protected bit last_i2c = 0;  // last frame ended in I2C timing
  protected bit seg_i2c = 0;  // last segment used I2C timing
  protected bit slow_sr = 0;  // next Sr releases SDA open drain

  `uvm_component_utils(i3c_controller_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap       = new("ap", this);
    event_ap = new("event_ap", this);
    work     = new();
  endfunction

  // Sends the next 7'h7E header slowly, for targets whose I2C spike filter is on
  // again after a reset
  function void restart_slowly();
    did_init = 0;
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    vif = cfg.vif;
  endfunction

  virtual task run_phase(uvm_phase phase);
    if (cfg.is_active != UVM_ACTIVE) return;
    vif.scl_drive(1);
    vif.sda_release();
    t_stop = $realtime;
    fork
      forever begin
        i3c_item it;
        seq_item_port.get_next_item(it);
        work.put(it);
        @(item_finished);
        seq_item_port.item_done();
      end
      serve();
    join
  endtask

  protected virtual task serve();
    wait (vif.rst_n !== 1'b0);
    forever begin
      i3c_item it;
      wait (work.num() > 0 || (!in_frame && vif.sda_i === 1'b0));
      if (work.try_get(it)) begin
        cur = it;
        execute(it);
        cur = null;
        `uvm_info("I3C_CTL", it.convert2string(), UVM_HIGH)
        ap.write(it);
        ->item_finished;
      end else begin
        target_start();
      end
    end
  endtask

  // Pulled SDA low by a target: clock a header and stop
  protected virtual task target_start();
    i3c_item it = i3c_item::type_id::create("target_start");
    it.op = I3C_OP_BUS_CHECK;
    execute(it);
  endtask

  protected virtual task execute(i3c_item it);
    it.status = I3C_ST_OK;
    it.events.delete();
    it.daa_found.delete();
    i2c = 0;
    case (it.op)
      I3C_OP_PRIVATE, I3C_OP_I2C: do_transfer(it);
      I3C_OP_CCC_BCAST:           do_ccc_broadcast(it);
      I3C_OP_CCC_DIRECT:          do_ccc_direct(it);
      I3C_OP_ENTDAA:              do_entdaa(it);
      I3C_OP_HDR_EXIT:            do_hdr_exit();
      I3C_OP_TARGET_RESET:        do_target_reset();
      I3C_OP_BUS_CHECK: begin
        open_broadcast(it);
        send_stop();
      end
      default:                    `uvm_error("I3C_CTL", "Unknown operation")
    endcase
  endtask

  // Operations ----------------------------------------------------------------
  protected virtual task do_transfer(i3c_item it);
    bit legacy = (it.op == I3C_OP_I2C);
    if (it.use_7e || need_7e) begin
      open_broadcast(it);
      if (!it.bcast_ack && !legacy) begin
        it.status = I3C_ST_BCAST_NACK;
        finish(it);
        return;
      end
    end
    foreach (it.segs[i]) begin
      bit ack, first;
      i3c_seg s = it.segs[i];
      i2c   = legacy;
      first = !in_frame;
      if (first) begin
        open_header({s.addr, s.dir}, it, ack);
      end else begin
        restart();
        header({s.addr, s.dir}, 0, ack);
      end
      segment_data(it, s, ack, legacy);
    end
    finish(it);
  endtask

  // Data phase of one segment
  protected virtual task segment_data(i3c_item it, i3c_seg s, bit ack, bit legacy);
    s.ack          = ack;
    seg_i2c        = legacy;
    s.n_bytes      = 0;
    s.target_ended = 0;
    s.data_nack    = 0;
    if (s.dir == I3C_READ) s.data.delete();
    if (!ack) begin
      it.status = I3C_ST_ADDR_NACK;
      return;
    end
    if (s.dir == I3C_WRITE) begin
      foreach (s.data[i]) begin
        if (legacy) begin
          bit nack;
          for (int b = 7; b >= 0; b--) begin
            bit x;
            bit_cycle(s.data[i][b], 1, x);
          end
          bit_cycle(1, 1, nack);
          s.n_bytes++;
          if (nack) begin
            s.data_nack = 1;
            it.status   = I3C_ST_DATA_NACK;
            break;
          end
        end else begin
          write_byte(s.data[i], s.err_parity_idx == i);
          s.n_bytes++;
        end
      end
    end else begin
      // An acknowledged read has at least one byte on the bus
      read_data(s, legacy);
    end
  endtask

  protected virtual task read_data(i3c_seg s, bit legacy);
    bit [7:0] d;
    bit       x;
    forever begin
      if (legacy) begin
        for (int b = 7; b >= 0; b--) bit_cycle(1, 1, d[b]);
        s.data.push_back(d);
        s.n_bytes++;
        bit_cycle(s.n_bytes >= s.rd_len, 1, x);
        if (s.n_bytes >= s.rd_len) return;
      end else begin
        bit ended;
        read_byte(s.n_bytes + 1 < s.rd_len, d, ended);
        s.data.push_back(d);
        s.n_bytes++;
        if (ended) s.target_ended = 1;
        if (ended || s.n_bytes >= s.rd_len) return;
      end
    end
  endtask

  protected virtual task do_ccc_broadcast(i3c_item it);
    open_broadcast(it);
    if (!it.bcast_ack) begin
      it.status = I3C_ST_BCAST_NACK;
      finish(it);
      return;
    end
    ccc_code(it);
    foreach (it.ccc_data[i]) write_byte(it.ccc_data[i], it.err_def_parity && !it.has_def && i == 0);
    finish(it);
    if (it.err_ccc_parity || it.err_def_parity || it.err_bcast_en) return;
    if (it.ccc == CCC_RSTDAA_B) cfg.table_h.reset_da();
    if (it.ccc == CCC_SETAASA) cfg.table_h.assign_all_static();
    if (it.ccc == CCC_RSTACT_B && it.ccc_data.size() > 0) begin
      cfg.table_h.note_rstact(null, it.ccc_data[0]);
    end
  endtask

  protected task ccc_code(i3c_item it);
    write_byte(it.ccc, it.err_ccc_parity);
    if (it.has_def) write_byte(it.def_byte, it.err_def_parity);
  endtask

  protected virtual task do_ccc_direct(i3c_item it);
    open_broadcast(it);
    if (!it.bcast_ack) begin
      it.status = I3C_ST_BCAST_NACK;
      finish(it);
      return;
    end
    ccc_code(it);
    foreach (it.segs[i]) begin
      bit     ack;
      i3c_seg s = it.segs[i];
      restart();
      header({s.addr, s.dir}, 0, ack);
      segment_data(it, s, ack, 0);
      if (ack && it.ccc == CCC_RSTACT_D && s.dir == I3C_WRITE && it.has_def)
        cfg.table_h.note_rstact(cfg.table_h.get_da(s.addr), it.def_byte);
      if (ack && it.ccc == CCC_GETSTATUS) cfg.table_h.note_getstatus(cfg.table_h.get_da(s.addr));
      if (ack && s.dir == I3C_WRITE && s.data.size() > 0 && s.err_parity_idx < 0) begin
        if (it.ccc == CCC_SETDASA) cfg.table_h.assign_from_sa(s.addr, s.data[0][7:1]);
        if (it.ccc == CCC_SETNEWDA) cfg.table_h.readdress(s.addr, s.data[0][7:1]);
      end
    end
    need_7e = 1;
    finish(it);
  endtask

  protected virtual task do_entdaa(i3c_item it);
    int unsigned rounds = 0, given = 0;
    bit broken = 0;
    it.ccc = CCC_ENTDAA;
    open_broadcast(it);
    if (!it.bcast_ack) begin
      it.status = I3C_ST_BCAST_NACK;
      send_stop();
      return;
    end
    write_byte(CCC_ENTDAA, it.err_ccc_parity);
    while (rounds < cfg.daa_max_rounds) begin
      bit ack, nack, x;
      bit             [63:0] id;
      bit             [ 6:0] da;
      i3c_daa_entry_t        e;
      if (it.daa_max != 0 && given >= it.daa_max) break;
      restart();
      header((int'(rounds) == it.err_daa_hdr_round) ? it.err_daa_hdr : {I3C_BCAST_ADDR, 1'b1}, 0,
             ack);
      if (int'(rounds) == it.err_daa_hdr_round) begin
        if (it.err_daa_continue) begin
          rounds++;
          continue;
        end
        broken = 1;
        break;
      end
      if (!ack) break;
      for (int b = 63; b >= 0; b--) bit_cycle(1, 1, id[b]);
      da = (given < it.daa_addrs.size()) ? it.daa_addrs[given] : cfg.alloc_da();
      for (int b = 6; b >= 0; b--) bit_cycle(da[b], 1, x);
      bit_cycle(i3c_odd_parity({1'b0, da}) ^ (int'(rounds) == it.err_daa_parity_round), 1, x);
      ack_cycle(0, nack);
      // Some targets hold this ACK until SCL falls, so do not push SDA high
      slow_sr = 1;
      e.pid = id[63:16];
      e.bcr = id[15:8];
      e.dcr = id[7:0];
      e.da = da;
      e.acked = !nack;
      if (!nack) begin
        it.daa_found.push_back(e);
        cfg.table_h.assign_from_daa(e.pid, e.bcr, e.dcr, da);
        given++;
      end else if (int'(rounds) != it.err_daa_parity_round) begin
        broken = 1;
        break;
      end
      rounds++;
    end
    if (broken || rounds >= cfg.daa_max_rounds) it.status = I3C_ST_DAA_ERROR;
    send_stop();
  endtask

  protected virtual task do_hdr_exit();
    if (!in_frame) begin
      start();
    end
    #(cfg.timing.ctl_hold);
    vif.sda_drive(1);
    repeat (4) begin
      #(cfg.timing.pp_low);
      vif.sda_drive(0);
      #(cfg.timing.pp_low);
      vif.sda_drive(1);
    end
    #(cfg.timing.pp_low);
    vif.sda_drive(0);
    send_stop();
  endtask

  // 14 SDA edges while SCL is low, then Sr and STOP in one SCL high phase
  protected virtual task do_target_reset();
    if (!in_frame) start();
    #(cfg.timing.ctl_hold);
    vif.sda_drive(1);
    repeat (7) begin
      #(cfg.timing.pp_low);
      vif.sda_drive(0);
      #(cfg.timing.pp_low);
      vif.sda_drive(1);
    end
    #(cfg.timing.pp_low);
    vif.scl_drive(1);
    #(cfg.timing.cbsr);
    vif.sda_drive(0);
    #(cfg.timing.cbp);
    vif.sda_drive(1);
    #(cfg.timing.ctl_overlap);
    vif.sda_release();
    settle();
    after_stop();
    begin
      i3c_device_cfg whole[$];
      cfg.table_h.reset_pattern(whole);
    end
    restart_slowly();  // spike filters may be on again
  endtask

  // Frame building blocks -----------------------------------------------------
  // START or Sr, then 7'h7E/W, serving target requests that win arbitration
  protected virtual task open_broadcast(i3c_item it);
    bit [7:0] h = {I3C_BCAST_ADDR, 1'b0};
    if (it.err_bcast_en) h = it.err_bcast_hdr;
    i2c = 0;
    open_header(h, it, it.bcast_ack);
    need_7e = 0;
  endtask

  protected virtual task open_header(bit [7:0] h, i3c_item it, output bit ack);
    bit [7:0] seen;
    if (in_frame) begin
      restart();
      header(h, 0, ack);
      return;
    end
    start();
    arbitrate(h, seen);
    if (seen === h) begin
      bit nack;
      if (i2c) bit_cycle(1, 1, nack);
      else ack_cycle(h[0], nack);
      ack = !nack;
      return;
    end
    begin
      bit keep = i2c;  // the request itself always uses I3C timing
      i2c = 0;
      serve_request(seen, it);
      i2c = keep;
    end
    restart();
    header(h, 0, ack);
  endtask

  // Sends a header after START while watching for a target that drives lower
  protected virtual task arbitrate(bit [7:0] h, output bit [7:0] seen);
    bit lost = 0;
    for (int b = 7; b >= 0; b--) begin
      bit_cycle(lost ? 1'b1 : h[b], 1, seen[b]);
      if (!lost && h[b] && !seen[b]) lost = 1;
    end
    if (!i2c) did_init = 1;
  endtask

  // Decides whether a target request is acknowledged. Override for a policy.
  virtual function bit accept_request(i3c_req_kind_e kind, bit [6:0] addr);
    return (kind == I3C_REQ_HOT_JOIN) ? cfg.hj_accept : cfg.ibi_accept;
  endfunction

  protected virtual task serve_request(bit [7:0] h, i3c_item it);
    i3c_event_info e = i3c_event_info::type_id::create("event");
    i3c_device_cfg d;
    bit known = 1, x;
    e.addr = h[7:1];
    if (h == {I3C_HJ_ADDR, 1'b0}) e.kind = I3C_REQ_HOT_JOIN;
    else begin
      e.kind = I3C_REQ_IBI;
      d      = cfg.table_h.get_da(e.addr);
      known  = h[0] && (d != null);
    end
    e.acked = known && accept_request(e.kind, e.addr);
    bit_cycle(!e.acked, 1, x);
    if (e.acked && e.kind == I3C_REQ_IBI && d.ibi_has_mdb()) begin
      bit ended = 0;
      while (!ended && e.payload.size() < cfg.ibi_max_bytes) begin
        bit [7:0] b;
        read_byte(e.payload.size() + 1 < cfg.ibi_max_bytes, b, ended);
        e.payload.push_back(b);
      end
    end
    it.events.push_back(e);
    event_ap.write(e);
    `uvm_info("I3C_CTL", e.convert2string(), UVM_MEDIUM)
  endtask

  protected virtual task finish(i3c_item it);
    if (!it.no_stop) send_stop();
  endtask

  // Header after Sr. The address is sent push-pull, the acknowledge open drain.
  protected virtual task header(bit [7:0] h, bit open_drain, output bit ack);
    bit x;
    for (int b = 7; b >= 0; b--) bit_cycle(h[b], open_drain || i2c, x);
    if (i2c) bit_cycle(1, 1, x);
    else ack_cycle(h[0], x);
    ack = !x;
  endtask

  // Acknowledge slot in I3C mode. After an acknowledged write header the
  // controller takes over the low level right after the SCL rise.
  protected virtual task ack_cycle(bit rnw_or_last, output bit nack);
    i3c_timing t = cfg.timing;
    #(t.ctl_hold);
    vif.sda_release();
    #(t.od_low - t.ctl_hold);
    nack = (vif.sda_i !== 1'b0);
    vif.scl_drive(1);
    #(t.ctl_overlap);
    if (!nack && !rnw_or_last) vif.sda_drive(0);
    #(t.od_high - t.ctl_overlap);
    vif.scl_drive(0);
  endtask

  protected virtual task write_byte(bit [7:0] d, bit bad_parity = 0);
    bit x;
    for (int b = 7; b >= 0; b--) bit_cycle(d[b], 0, x);
    bit_cycle(i3c_odd_parity(d) ^ bad_parity, 0, x);
  endtask

  // Reads one byte and handles the T-bit. want_more = 0 with T = 1 aborts the
  // read with a Repeated START; ended is set when the target finished.
  protected virtual task read_byte(bit want_more, output bit [7:0] d, output bit ended);
    i3c_timing t = cfg.timing;
    bit        tbit;
    #(t.ctl_hold);
    vif.sda_release();
    for (int b = 7; b >= 0; b--) begin
      #(b == 7 ? t.pp_low - t.ctl_hold : t.pp_low);
      d[b] = (vif.sda_i === 1'b1);
      vif.scl_drive(1);
      #(t.pp_high);
      vif.scl_drive(0);
    end
    #(t.pp_low);
    tbit = (vif.sda_i === 1'b1);
    vif.scl_drive(1);
    ended = !tbit;
    if (!tbit) begin
      #(t.ctl_overlap);
      vif.sda_drive(0);
      #(t.pp_high - t.ctl_overlap);
    end else if (!want_more) begin
      #(t.cbsr);
      vif.sda_drive(0);
      #(t.casr);
      sr_done = 1;
    end else begin
      #(t.pp_high);
    end
    vif.scl_drive(0);
  endtask


  // Bit level -----------------------------------------------------------------
  // Called with SCL low, returns with SCL low
  protected virtual task bit_cycle(bit v, bit open_drain, output bit seen);
    i3c_timing t = cfg.timing;
    realtime lo, hi, hd;
    lo = i2c ? t.i2c_low : (open_drain ? t.od_low : t.pp_low);
    hi = i2c ? t.i2c_high : (open_drain ? (did_init ? t.od_high : t.init_high) : t.pp_high);
    hd = i2c ? t.i2c_hold : t.ctl_hold;
    #(hd);
    if (open_drain) vif.sda_open_drain(v);
    else vif.sda_drive(v);
    #(lo - hd);
    scl_rise();
    seen = (vif.sda_i === 1'b1);
    #(hi);
    vif.scl_drive(0);
  endtask

  // Raises SCL; in I2C mode the target may stretch the clock
  protected virtual task scl_rise();
    if (i2c && cfg.i2c_scl_open_drain) begin
      realtime t0 = $realtime;
      vif.scl_open_drain(1);
      #1ps;
      while (vif.scl_i !== 1'b1 && $realtime - t0 < cfg.timing.stretch_max) #1ns;
      if (vif.scl_i !== 1'b1) begin
        `uvm_error("I3C_CTL", "Clock stretch longer than timing.stretch_max")
        if (cur != null) cur.status = I3C_ST_TIMEOUT;
      end
    end else begin
      vif.scl_drive(1);
    end
  endtask

  protected virtual task start();
    i3c_timing t = cfg.timing;
    realtime   need = (i2c || last_i2c) ? t.i2c_buf : t.buf_free;
    if (vif.sda_i !== 1'b0 && $realtime - t_stop < need) #(need - ($realtime - t_stop));
    vif.sda_open_drain(0);
    #(i2c ? t.i2c_hd_sta : (did_init ? t.cas : t.init_cas));
    vif.scl_drive(0);
    in_frame = 1;
    sr_done  = 0;
    cfg.table_h.note_start();
  endtask

  // After an I2C segment the target still holds SDA for the I2C data hold time,
  // so the Repeated START keeps I2C timing even if I3C traffic follows
  protected virtual task restart();
    i3c_timing t = cfg.timing;
    bit        next = i2c;
    if (sr_done) begin
      sr_done = 0;
      return;
    end
    i2c = i2c || seg_i2c;
    #(i2c ? t.i2c_hold : t.ctl_hold);
    if (i2c || slow_sr) vif.sda_open_drain(1);
    else vif.sda_drive(1);
    #(i2c ? t.i2c_low : (slow_sr ? t.od_low : t.pp_low));
    slow_sr = 0;
    scl_rise();
    #(i2c ? t.i2c_su_sta : t.cbsr);
    vif.sda_open_drain(0);
    #(i2c ? t.i2c_hd_sta : t.casr);
    vif.scl_drive(0);
    i2c     = next;
    seg_i2c = 0;
  endtask

  protected virtual task send_stop();
    i3c_timing t = cfg.timing;
    i2c = i2c || seg_i2c;
    #(i2c ? t.i2c_hold : t.ctl_hold);
    vif.sda_open_drain(0);
    #(i2c ? t.i2c_low : t.pp_low);
    scl_rise();
    #(i2c ? t.i2c_su_sto : t.cbp);
    vif.sda_release();
    settle();
    after_stop();
  endtask

  // Waits for the pull-up to raise SDA, so that the end of our own STOP is not
  // mistaken for a target that pulls SDA low
  protected virtual task settle();
    realtime t0 = $realtime;
    while (vif.sda_i !== 1'b1 && $realtime - t0 < cfg.timing.stretch_max) #1ns;
    if (vif.sda_i !== 1'b1) `uvm_error("I3C_CTL", "SDA stays low after STOP")
  endtask

  protected function void after_stop();
    vif.scl_drive(1);
    in_frame = 0;
    need_7e  = 0;
    sr_done  = 0;
    seg_i2c  = 0;
    slow_sr  = 0;
    last_i2c = i2c;
    t_stop   = $realtime;
  endfunction
endclass
