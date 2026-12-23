//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_target_driver.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Reactive model of an I3C target, an I2C target, or both.
//                Answers private transfers, CCCs and address assignment,
//                raises In-Band Interrupts and Hot-Join requests, and
//                detects the errors TE0 to TE5.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_target_driver extends uvm_driver #(i3c_target_req);
  i3c_agent_cfg                          cfg;
  virtual i3c_if                         vif;
  i3c_target_app                         app;
  i3c_target_state                       st;
  i3c_bit_sampler                        smp;
  uvm_analysis_port #(i3c_bus_seg)       ap;  // segments seen by this target

  protected i3c_target_req               req_h;  // request waiting for the bus
  protected event                        req_done;
  protected i3c_event_e                  ev;  // last bus event
  protected bit                          in_frame;
  protected bit                          ccc_valid;
  protected bit                    [7:0] ccc;
  protected bit                          ccc_has_def;
  protected bit                    [7:0] ccc_def;
  protected realtime                     t_stop                                 = 0;

  `uvm_component_utils(i3c_target_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    app = i3c_target_app::type_id::create("app", this);
    st  = i3c_target_state::type_id::create("st");
    smp = i3c_bit_sampler::type_id::create("smp");
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    vif = cfg.vif;
    smp.vif = vif;
    app.addr_bytes = cfg.dev.reg_addr_bytes;
    st.reset(cfg);
  endfunction

  virtual task run_phase(uvm_phase phase);
    fork
      request_thread();
      bus_thread();
    join
  endtask

  // Requests ------------------------------------------------------------------
  protected virtual task request_thread();
    forever begin
      i3c_target_req r;
      seq_item_port.get_next_item(r);
      r.acked = 0;
      r.refused = 0;
      r.attempts = 0;
      if (cfg.is_active == UVM_ACTIVE) begin
        if (!request_allowed(r)) r.refused = 1;
        else begin
          st.pending_int = (r.kind == I3C_REQ_IBI) ? 4'd1 : st.pending_int;
          req_h = r;
          @(req_done);
          st.pending_int = 0;
        end
      end
      seq_item_port.item_done();
    end
  endtask

  // May the request be raised at all in the present protocol state?
  virtual function bit request_allowed(i3c_target_req r);
    if (r.kind == I3C_REQ_IBI)
      return st.da_valid && st.ibi_en && cfg.dev.ibi_capable() && !cfg.dev.is_i2c_only;
    return !st.da_valid && st.hj_en && !cfg.dev.is_i2c_only;
  endfunction

  protected function void finish_request(bit acked, bit refused);
    if (req_h == null) return;
    req_h.acked = acked;
    req_h.refused = refused;
    req_h = null;
    ->req_done;
  endfunction

  // Drops a request that became illegal, for example after DISEC
  protected function void recheck_request();
    if (req_h != null && !request_allowed(req_h)) finish_request(0, 1);
  endfunction

  // Bus -----------------------------------------------------------------------
  protected virtual task bus_thread();
    vif.sda_release();
    vif.scl_release();
    wait (vif.rst_n !== 1'b0);
    forever begin
      if (vif.rst_n === 1'b0) begin
        vif.sda_release();
        vif.scl_release();
        st.reset(cfg);
        app.reset();
        ccc_valid = 0;
        finish_request(0, 1);
        wait (vif.rst_n === 1'b1);
        t_stop = $realtime;
      end
      idle_wait();
      check_patterns();
      if (ev == I3C_EV_START) frame();
    end
  endtask

  // Waits for START, or creates one when a request is pending
  protected virtual task idle_wait();
    bit raised = 0;
    recheck_request();
    // The outer fork keeps disable fork away from the other threads
    fork
      begin
        fork
          smp.next(ev);
          begin
            realtime need;
            // No member of req_h in a wait condition: a null handle there is fatal
            while (req_h == null || req_h.passive_only) @(req_h);
            need = (req_h.kind == I3C_REQ_IBI) ? cfg.timing.aval : cfg.timing.idle;
            if ($realtime - t_stop < need) #(need - ($realtime - t_stop));
            if (vif.scl_i === 1'b1 && vif.sda_i === 1'b1) begin
              raised = 1;
              vif.sda_open_drain(0);
            end
            wait (0);
          end
        join_any
        disable fork;
      end
    join
    if (raised && ev != I3C_EV_START) vif.sda_release();
  endtask

  // Bit level -----------------------------------------------------------------
  // Received byte plus ninth bit. done is 0 if the frame ended early.
  protected task rx_bits(int n, output bit [63:0] v, output bit done);
    v = 0;
    done = 0;
    for (int i = 0; i < n; i++) begin
      smp.next(ev);
      if (ev != I3C_EV_BIT) return;
      v = {v[62:0], smp.value};
    end
    done = 1;
  endtask

  // Drives one bit in the current low phase and waits for its end
  protected task tx_bit(bit v, bit open_drain, realtime delay, bit release_after_rise,
                        output bit seen);
    #(delay);
    if (open_drain) vif.sda_open_drain(v);
    else vif.sda_drive(v);
    smp.release_on_rise = release_after_rise;
    smp.release_delay   = cfg.timing.tgt_release;
    smp.next(ev);
    smp.release_on_rise = 0;
    seen = smp.value;
    if (ev != I3C_EV_BIT) vif.sda_release();
  endtask

  // Address acknowledge. In I3C mode a write ACK is released on the SCL rise,
  // because the controller takes SDA over; a read ACK is held into the first
  // data bit.
  protected task ack_address(bit ack, i3c_dir_e dir, bit i2c);
    bit seen;
    if (!ack) begin
      vif.sda_release();
      smp.next(ev);
      return;
    end
    if (i2c && cfg.i2c_stretch_percent > $urandom_range(99)) begin
      vif.scl_open_drain(0);
      #(cfg.i2c_stretch_time);
      vif.sda_open_drain(0);
      #(cfg.timing.i2c_su_sta);
      vif.scl_release();
    end
    tx_bit(0, 1, i2c ? cfg.timing.i2c_sco : cfg.timing.tgt_sco, !i2c && (dir == I3C_WRITE), seen);
  endtask

  // Frame ---------------------------------------------------------------------
  protected virtual task frame();
    bit after_start = 1;
    in_frame        = 1;
    ccc_valid       = 0;
    st.rstact_valid = 0;  // RSTACT lasts until the next START
    smp.next(ev);  // SCL falls after START
    vif.sda_release();
    while (ev != I3C_EV_STOP && ev != I3C_EV_RESET) begin
      if (st.in_hdr) wait_hdr_exit();
      else header(after_start);
      after_start = 0;
      if (ev == I3C_EV_BIT) skip_to_boundary();
      check_patterns();
      if (ev == I3C_EV_START) begin
        smp.next(ev);
        // STOP right after Sr in one SCL high phase ends a reset pattern
        if (ev == I3C_EV_BIT) continue;
      end
    end
    vif.sda_release();
    ccc_valid = 0;
    in_frame  = 0;
    t_stop    = $realtime;
  endtask

  // Ignores bits until START, STOP or reset; recognizes the two patterns
  protected virtual task skip_to_boundary();
    vif.sda_release();
    do begin
      smp.next(ev);
    end while (ev == I3C_EV_BIT);
    check_patterns();
  endtask

  protected virtual task wait_hdr_exit();
    while (st.in_hdr) begin
      smp.next(ev);
      if (ev == I3C_EV_RESET) return;
      check_patterns();
    end
  endtask

  // Called on START/STOP: sda_falls holds the SDA activity of the low phase.
  // It is cleared once a pattern is recognized, so a second call is harmless.
  protected task check_patterns();
    if (ev == I3C_EV_STOP && smp.sda_falls >= 4) begin
      st.in_hdr = 0;
      st.hdr_exits++;
      smp.sda_falls = 0;
    end else if (ev == I3C_EV_START && smp.sda_falls >= 7) begin
      smp.next(ev);
      if (ev == I3C_EV_STOP) begin
        st.in_hdr = 0;
        target_reset();
      end
    end
  endtask

  // Target reset pattern received
  virtual function void target_reset();
    if (st.rstact_valid && st.rstact == 8'h00) begin
      // no reset requested
    end else if ((st.rstact_valid && st.rstact == 8'h02) || st.escalate) begin
      st.chip_resets++;
      st.reset(cfg);
      app.reset();
    end else begin
      st.periph_resets++;
      st.protocol_error = 0;
      if (cfg.dev.periph_reset_drops_da) st.da_valid = 0;
      if (!st.rstact_valid) st.escalate = 1;
    end
    st.rstact_valid = 0;
  endfunction

  // Error types TE0 and TE1 stop all traffic until the HDR exit pattern
  protected function void target_error(int te);
    st.te_count[te]++;
    st.protocol_error = 1;
    if (te inside {0, 1}) st.in_hdr = 1;
    `uvm_info("I3C_TGT", $sformatf("Error type TE%0d detected", te), UVM_MEDIUM)
  endfunction

  // Address header, with arbitration when a request is pending
  protected virtual task header(bit after_start);
    bit [7:0] own, h;
    bit contend, lost;
    bit       [6:0] a;
    i3c_dir_e       dir;
    bit             ack;
    recheck_request();
    contend = after_start && (req_h != null);
    if (contend) begin
      own = (req_h.kind == I3C_REQ_IBI) ? {st.da, 1'b1} : {I3C_HJ_ADDR, 1'b0};
      req_h.attempts++;
    end
    lost = !contend;
    for (int i = 7; i >= 0; i--) begin
      if (!lost) begin
        #(cfg.timing.tgt_sco);
        vif.sda_open_drain(own[i]);
      end
      smp.next(ev);
      if (ev != I3C_EV_BIT) begin
        vif.sda_release();
        return;
      end
      h[i] = smp.value;
      if (!lost && own[i] && !smp.value) begin
        lost = 1;
        vif.sda_release();
      end
    end
    if (!lost) begin
      own_request();
      return;
    end
    if (contend && req_h != null && req_h.attempts >= cfg.req_retry_max) finish_request(0, 0);
    a   = h[7:1];
    dir = i3c_dir_e'(h[0]);

    // Legacy-only device
    if (cfg.dev.is_i2c_only) begin
      if (cfg.dev.has_static_addr && a == cfg.dev.static_addr) i2c_segment(dir);
      else skip_to_boundary();
      return;
    end

    if (a == I3C_BCAST_ADDR && dir == I3C_WRITE) begin
      ccc_valid = 0;
      ack_address(1, dir, 0);
      if (ev == I3C_EV_BIT) broadcast_segment();
      return;
    end
    if (i3c_is_te0_header(a, dir)) begin
      target_error(0);
      return;
    end
    if (ccc_valid) begin
      bit match = (ccc == CCC_SETDASA) ? (cfg.dev.has_static_addr && !st.da_valid &&
                                          a == cfg.dev.static_addr)
                                       : (st.da_valid && a == st.da);
      if (match) direct_ccc_segment(a, dir);
      else skip_to_boundary();
      return;
    end
    if (st.da_valid && (a == st.da || (cfg.err_ack_foreign_addr && a == cfg.foreign_addr)))
      private_segment(a, dir);
    else if (!st.da_valid && cfg.dev.has_static_addr && a == cfg.dev.static_addr) i2c_segment(dir);
    else skip_to_boundary();
  endtask

  // We won arbitration: acknowledge slot, then payload
  protected virtual task own_request();
    bit ok;
    vif.sda_release();
    smp.next(ev);
    if (ev != I3C_EV_BIT) return;
    ok = !smp.value;
    if (!ok) begin
      if (req_h.attempts >= cfg.req_retry_max) finish_request(0, 0);
      return;
    end
    if (req_h.kind == I3C_REQ_IBI && cfg.dev.ibi_has_mdb() && !cfg.err_ibi_without_mdb) begin
      i3c_byte_q p = req_h.payload;
      int n, sent;
      if (p.size() == 0) p.push_back(8'h00);
      n = p.size();
      if (st.ibi_max != 0 && n > st.ibi_max) n = st.ibi_max;
      tx_payload(p, n, sent);
    end
    finish_request(1, 0);
  endtask

  // Sends n bytes with T-bits, the last one with T = 0
  protected virtual task tx_payload(i3c_byte_q p, int n, output int sent);
    bit seen;
    sent = 0;
    for (int i = 0; i < n; i++) begin
      tx_byte_t(p[i], i == n - 1, seen);
      if (ev != I3C_EV_BIT) begin
        if (smp.pending_bit && seen) sent++;
        return;
      end
      sent++;
    end
  endtask

  protected task tx_byte_t(bit [7:0] d, bit last, output bit seen);
    seen = 0;
    for (int b = 7; b >= 0; b--) begin
      bit s;
      tx_bit(d[b], 0, cfg.timing.tgt_sco, 0, s);
      if (ev != I3C_EV_BIT) return;
    end
    tx_bit(!last, 0, cfg.timing.tgt_sco, 1, seen);
  endtask

  // I3C private transfer ------------------------------------------------------
  protected virtual task private_segment(bit [6:0] a, i3c_dir_e dir);
    i3c_bus_seg s = new_seg(I3C_SEG_PRIVATE, a, dir);
    bit         ok;
    ok = !(cfg.nack_percent > $urandom_range(99));
    if (ok) ok = (dir == I3C_READ) ? app.read_begin() : app.write_begin();
    s.ack = ok;
    ack_address(ok, dir, 0);
    if (ok && ev == I3C_EV_BIT) begin
      if (dir == I3C_WRITE) private_write(s);
      else private_read(s);
    end
    publish(s);
  endtask

  protected virtual task private_write(i3c_bus_seg s);
    bit [63:0] v;
    bit        done;
    forever begin
      rx_bits(9, v, done);
      if (!done) return;
      if (v[0] != i3c_odd_parity(v[8:1])) begin
        target_error(2);
        s.parity_error = 1;
        return;
      end
      if (st.mwl == 0 || s.data.size() < st.mwl) void'(app.write_byte(v[8:1]));
      s.data.push_back(v[8:1]);
    end
  endtask

  protected virtual task private_read(i3c_bus_seg s);
    int unsigned idx = 0;
    forever begin
      bit [7:0] d;
      bit last, seen;
      app.read_byte(idx, d, last);
      if (st.mrl != 0 && idx + 1 >= st.mrl) last = 1;
      if (cfg.err_corrupt_read && idx == 0) d[0] = ~d[0];
      tx_byte_t(d, last, seen);
      if (ev != I3C_EV_BIT && !(smp.pending_bit && seen)) return;
      s.data.push_back(d);
      app.read_done(idx);
      idx++;
      if (ev != I3C_EV_BIT || last) begin
        s.target_ended = last;
        return;
      end
    end
  endtask

  // Legacy I2C transfer -------------------------------------------------------
  protected virtual task i2c_segment(i3c_dir_e dir);
    i3c_bus_seg s = new_seg(I3C_SEG_I2C, cfg.dev.static_addr, dir);
    bit ok, seen;
    ok = !(cfg.nack_percent > $urandom_range(99));
    if (ok) ok = (dir == I3C_READ) ? app.read_begin() : app.write_begin();
    s.ack = ok;
    ack_address(ok, dir, 1);
    if (ok && ev == I3C_EV_BIT) begin
      if (dir == I3C_WRITE) begin
        forever begin
          bit [63:0] v;
          bit done, a;
          #(cfg.timing.i2c_sco);
          vif.sda_release();
          rx_bits(8, v, done);
          if (!done) break;
          a = app.write_byte(v[7:0]);
          s.data.push_back(v[7:0]);
          tx_bit(!a, 1, cfg.timing.i2c_sco, 0, seen);
          if (!a || ev != I3C_EV_BIT) break;
        end
      end else begin
        int unsigned idx = 0;
        forever begin
          bit [7:0] d;
          bit       last;
          app.read_byte(idx, d, last);
          if (cfg.err_corrupt_read && idx == 0) d[0] = ~d[0];
          for (int b = 7; b >= 0 && ev == I3C_EV_BIT; b--)
          tx_bit(d[b], 1, cfg.timing.i2c_sco, 0, seen);
          if (ev != I3C_EV_BIT) break;
          s.data.push_back(d);
          app.read_done(idx);
          idx++;
          #(cfg.timing.i2c_sco);
          vif.sda_release();
          smp.next(ev);
          if (ev != I3C_EV_BIT || smp.value) break;  // NACK ends the read
        end
      end
    end
    publish(s);
  endtask

  // CCC -----------------------------------------------------------------------
  protected virtual task broadcast_segment();
    bit        [63:0] v;
    bit               done;
    i3c_byte_q        d;
    rx_bits(9, v, done);
    if (!done) return;  // 7'h7E/W followed by Sr or STOP
    if (v[0] != i3c_odd_parity(v[8:1])) begin
      target_error(1);
      return;
    end
    ccc         = v[8:1];
    ccc_valid   = i3c_ccc_is_direct(ccc);
    ccc_has_def = 0;
    if (ccc == CCC_ENTDAA) begin
      daa_rounds();
      return;
    end
    if (i3c_ccc_is_enthdr(ccc)) begin
      st.in_hdr = 1;
      return;
    end
    forever begin
      rx_bits(9, v, done);
      if (!done) break;
      if (v[0] != i3c_odd_parity(v[8:1])) begin
        target_error(2);
        ccc_valid = 0;
        return;
      end
      d.push_back(v[8:1]);
    end
    if (ccc_valid) begin
      ccc_has_def = (d.size() > 0);
      ccc_def     = ccc_has_def ? d[0] : 8'h00;
    end else begin
      void'(apply_set_ccc(ccc, d));
    end
    recheck_request();
  endtask

  // Broadcast or direct SET. Returns 0 if the command is not supported.
  virtual function bit apply_set_ccc(bit [7:0] code, i3c_byte_q d);
    bit [7:0] c = (code == CCC_RSTACT_D) ? CCC_RSTACT_B : (code & 8'h7F);
    if (code == CCC_SETDASA) begin
      if (d.size() < 1) return 0;
      st.da = d[0][7:1];
      st.da_valid = 1;
      return 1;
    end
    if (code == CCC_SETNEWDA) begin
      if (d.size() < 1) return 0;
      st.da = d[0][7:1];
      return 1;
    end
    case (c)
      CCC_ENEC_B, CCC_DISEC_B:
      if (d.size() > 0) begin
        bit on = (c == CCC_ENEC_B);
        if (d[0][I3C_EVB_INT]) st.ibi_en = on;
        if (d[0][I3C_EVB_CR]) st.cr_en = on;
        if (d[0][I3C_EVB_HJ]) st.hj_en = on;
      end
      CCC_ENTAS0_B, CCC_ENTAS1_B, CCC_ENTAS2_B, CCC_ENTAS3_B: st.activity = 2'(c - CCC_ENTAS0_B);
      CCC_RSTDAA_B:
      if (code == CCC_RSTDAA_B) begin
        st.da_valid = 0;
      end
      CCC_SETMWL_B: if (d.size() >= 2) st.mwl = {d[0], d[1]};
      CCC_SETMRL_B:
      if (d.size() >= 2) begin
        st.mrl = {d[0], d[1]};
        if (d.size() >= 3) st.ibi_max = d[2];
      end
      CCC_SETAASA:
      if (cfg.dev.has_static_addr && !st.da_valid) begin
        st.da = cfg.dev.static_addr;
        st.da_valid = 1;
      end
      CCC_RSTACT_B:
      if (d.size() > 0) begin
        st.rstact       = d[0];
        st.rstact_valid = 1;
        st.escalate     = 0;
      end
      default: return 0;
    endcase
    return 1;
  endfunction

  // Direct SET codes this model acknowledges
  virtual function bit supports_set(bit [7:0] code);
    return code inside {CCC_ENEC_D, CCC_DISEC_D, CCC_ENTAS0_D, CCC_ENTAS1_D, CCC_ENTAS2_D,
                        CCC_ENTAS3_D, CCC_SETDASA, CCC_SETNEWDA, CCC_SETMWL_D,
                        CCC_SETMRL_D, CCC_RSTACT_D};
  endfunction

  // Data returned for a direct GET. Returns 0 if not supported.
  virtual function bit get_ccc_data(bit [7:0] code, output i3c_byte_q d);
    d.delete();
    case (code)
      CCC_GETPID: for (int i = 5; i >= 0; i--) d.push_back(cfg.dev.pid[8*i+:8]);
      CCC_GETBCR: d.push_back(cfg.dev.bcr);
      CCC_GETDCR: d.push_back(cfg.dev.dcr);
      CCC_GETMWL: begin
        d.push_back(st.mwl[15:8]);
        d.push_back(st.mwl[7:0]);
      end
      CCC_GETMRL: begin
        d.push_back(st.mrl[15:8]);
        d.push_back(st.mrl[7:0]);
        if (cfg.dev.ibi_has_mdb()) d.push_back(st.ibi_max);
      end
      CCC_GETSTATUS: begin
        if (ccc_has_def && ccc_def != 8'h00) return 0;
        d.push_back(8'h00);
        d.push_back({st.activity, st.protocol_error, 1'b0, st.pending_int});
        st.protocol_error = 0;
        st.escalate       = 0;
      end
      CCC_GETMXDS: begin
        if (!cfg.dev.speed_limited() || ccc_has_def) return 0;
        d.push_back(cfg.dev.maxwr);
        d.push_back(cfg.dev.maxrd);
        if (cfg.dev.maxrd[6]) for (int i = 0; i < 3; i++) d.push_back(cfg.dev.maxrdturn[8*i+:8]);
      end
      CCC_GETCAPS: begin
        if (ccc_has_def) return 0;
        d = cfg.dev.caps;
      end
      CCC_RSTACT_D: begin  // time needed by a reset
        if (!ccc_has_def || !(ccc_def inside {8'h81, 8'h82})) return 0;
        d.push_back(ccc_def[0] ? cfg.dev.rst_time_periph : cfg.dev.rst_time_chip);
      end
      default:    return 0;
    endcase
    return 1;
  endfunction

  protected virtual task direct_ccc_segment(bit [6:0] a, i3c_dir_e dir);
    i3c_bus_seg s = new_seg(I3C_SEG_CCC_DIRECT, a, dir);
    int         want = i3c_ccc_direction(ccc);
    i3c_byte_q  d;
    s.ccc      = ccc;
    s.has_def  = ccc_has_def;
    s.def_byte = ccc_def;
    if ((want == 0 && dir == I3C_READ) || (want == 1 && dir == I3C_WRITE)) begin
      target_error(5);
      ack_address(0, dir, 0);
      publish(s);
      return;
    end
    if (dir == I3C_READ) begin
      int sent;
      s.ack = get_ccc_data(ccc, d);
      ack_address(s.ack, dir, 0);
      if (s.ack && ev == I3C_EV_BIT) begin
        tx_payload(d, d.size(), sent);
        s.target_ended = (sent == d.size());
        while (d.size() > sent) void'(d.pop_back());
        s.data = d;
      end
    end else begin
      bit bad = 0;
      s.ack = supports_set(ccc);
      ack_address(s.ack, dir, 0);
      if (s.ack && ev == I3C_EV_BIT) begin
        forever begin
          bit [63:0] v;
          bit        done;
          rx_bits(9, v, done);
          if (!done) break;
          if (v[0] != i3c_odd_parity(v[8:1])) begin
            target_error(2);
            bad = 1;
            s.parity_error = 1;
            break;
          end
          d.push_back(v[8:1]);
        end
        s.data = d;
        if (!bad) begin
          if (ccc == CCC_RSTACT_D && ccc_has_def) begin
            d.delete();
            d.push_back(ccc_def);
          end
          void'(apply_set_ccc(ccc, d));
        end
      end
    end
    recheck_request();
    publish(s);
  endtask

  // ENTDAA --------------------------------------------------------------------
  protected virtual task daa_rounds();
    forever begin
      bit [63:0] v, own;
      bit done, lost, ok;
      // Reach Sr
      if (ev == I3C_EV_BIT) skip_to_boundary();
      if (ev != I3C_EV_START) return;
      smp.next(ev);
      if (ev != I3C_EV_BIT) return;
      rx_bits(8, v, done);
      if (!done) return;
      if (v[7:0] != {I3C_BCAST_ADDR, 1'b1}) begin
        target_error(4);
        ack_address(0, I3C_READ, 0);
        continue;  // only STOP ends the assignment
      end
      if (st.da_valid) begin
        ack_address(0, I3C_READ, 0);
        continue;
      end
      ack_address(1, I3C_READ, 0);
      if (ev != I3C_EV_BIT) return;
      own  = {cfg.dev.pid, cfg.dev.bcr, cfg.dev.dcr};
      lost = 0;
      for (int i = 63; i >= 0; i--) begin
        bit seen;
        if (lost) begin
          smp.next(ev);
        end else begin
          tx_bit(own[i], 1, cfg.timing.tgt_sco, 0, seen);
          if (ev == I3C_EV_BIT && own[i] && !seen) begin
            lost = 1;
            vif.sda_release();
          end
        end
        if (ev != I3C_EV_BIT) return;
      end
      #(cfg.timing.tgt_sco);
      vif.sda_release();
      if (lost) continue;
      rx_bits(8, v, done);
      if (!done) return;
      ok = (v[0] == i3c_odd_parity({1'b0, v[7:1]}));
      if (!ok) target_error(3);
      if (cfg.err_nack_da) ok = 0;
      // No data follows, so the ACK stays low until SCL falls. A release at the
      // SCL rise is a STOP on the bus of a controller that keeps SDA open drain.
      ack_address(ok, I3C_READ, 0);
      if (ok) begin
        st.da       = v[7:1];
        st.da_valid = 1;
        recheck_request();
      end
      if (ev != I3C_EV_BIT && ev != I3C_EV_START) return;
    end
  endtask

  // Helpers -------------------------------------------------------------------
  protected function i3c_bus_seg new_seg(i3c_seg_kind_e k, bit [6:0] a, i3c_dir_e dir);
    i3c_bus_seg s = i3c_bus_seg::type_id::create("tgt_seg");
    s.kind    = k;
    s.addr    = a;
    s.dir     = dir;
    s.dev     = cfg.dev;
    s.t_start = $realtime;
    return s;
  endfunction

  protected function void publish(i3c_bus_seg s);
    s.t_end = $realtime;
    ap.write(s);
  endfunction
endclass
