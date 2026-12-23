//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_monitor.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Passive decoder of the bus. Publishes one i3c_bus_seg per
//                segment and feeds the checker.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_monitor extends uvm_monitor;
  virtual i3c_if                         vif;
  i3c_checker                            chk;  // may be null
  i3c_limits                             limits;
  i3c_bus_table                          bus_table;  // addresses learnt by snooping
  bit                                    start_da_read_is_ibi                        = 1;
  uvm_analysis_port #(i3c_bus_seg)       ap;
  uvm_analysis_port #(int)               frame_ap;  // frame count, at every STOP

  protected i3c_bit_sampler              smp;
  protected i3c_event_e                  ev;
  protected i3c_bus_seg                  cur;
  protected bit                          ccc_open;  // direct CCC context
  protected bit                          daa_open;
  protected bit                          in_hdr;
  protected bit                    [7:0] ccc;
  protected bit                          ccc_has_def;
  protected bit                    [7:0] ccc_def;
  protected realtime                     t_stop                                      = -1;
  protected int                          frames                                      = 0;

  `uvm_component_utils(i3c_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap        = new("ap", this);
    frame_ap  = new("frame_ap", this);
    bus_table = new("bus_table");
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    smp = i3c_bit_sampler::type_id::create("smp");
  endfunction

  virtual task run_phase(uvm_phase phase);
    smp.vif = vif;
    forever begin
      if (vif.rst_n === 1'b0) wait (vif.rst_n === 1'b1);
      smp.next(ev);
      if (ev == I3C_EV_START) frame();
      else if (ev == I3C_EV_STOP) begin
        void'(pattern());
        t_stop = $realtime;
        frame_ap.write(++frames);
      end
    end
  endtask

  protected virtual task frame();
    bit after_start = 1;
    ccc_open = 0;
    daa_open = 0;
    bus_table.note_start();
    if (chk != null && t_stop >= 0)
      chk.check_rule(I3C_TIM_BUF, smp.t_sda - t_stop >= limits.buf_free - limits.eps, $sformatf(
                     "Bus free time %0.2f ns", smp.t_sda - t_stop));
    leave_start();
    while (ev == I3C_EV_BIT) begin
      if (in_hdr) begin
        do smp.next(ev); while (ev == I3C_EV_BIT);
      end else begin
        segment(after_start);
      end
      after_start = 0;
      if (ev == I3C_EV_BIT) begin  // rest of an undecodable segment
        do smp.next(ev); while (ev == I3C_EV_BIT);
      end
      if (pattern()) break;
      if (ev == I3C_EV_START && smp.sda_falls >= 7) begin
        smp.next(ev);  // STOP completes a target reset
        if (ev == I3C_EV_STOP) emit_pattern(I3C_SEG_TARGET_RESET);
      end else if (ev == I3C_EV_START) begin
        leave_start();
      end
    end
    t_stop = $realtime;
    frame_ap.write(++frames);
  endtask

  // START/Sr hold time, returns after SCL fell
  protected task leave_start();
    realtime t0 = smp.t_sda;
    smp.next(ev);
    if (chk != null && ev == I3C_EV_BIT)
      chk.check_rule(I3C_TIM_CAS, smp.t_fall - t0 >= limits.cas - limits.eps, $sformatf(
                     "START to SCL low %0.2f ns", smp.t_fall - t0));
  endtask

  // Recognizes the HDR exit pattern when a STOP arrives
  protected function bit pattern();
    if (ev == I3C_EV_STOP && smp.sda_falls >= 4) begin
      emit_pattern(I3C_SEG_HDR_EXIT);
      in_hdr = 0;
      smp.sda_falls = 0;
      return 1;
    end
    return 0;
  endfunction

  protected function void emit_pattern(i3c_seg_kind_e k);
    i3c_bus_seg s = i3c_bus_seg::type_id::create("pattern");
    s.kind    = k;
    s.t_start = $realtime;
    s.t_end   = $realtime;
    s.ended_by_stop = 1;
    if (k == I3C_SEG_TARGET_RESET) bus_table.reset_pattern(s.reset_devs);
    ap.write(s);
  endfunction

  // Reads up to n bits. got = n when complete. The last bit of a read may be
  // cut short by a Repeated START in its high phase; it still counts.
  protected task bits(int n, i3c_phase_e ph, output bit [63:0] v, output int got);
    v   = 0;
    got = 0;
    for (int i = 0; i < n; i++) begin
      smp.next(ev);
      if (ev != I3C_EV_BIT) begin
        if (smp.pending_bit && i == n - 1 && n > 1) begin
          v = {v[62:0], smp.value};
          got++;
        end
        if (chk != null && smp.pending_bit && smp.sda_falls < 4) boundary_timing();
        return;
      end
      v = {v[62:0], smp.value};
      got++;
      if (chk != null) chk.bit_timing(smp, ph, 1);
      if (cur != null && ph == I3C_PH_PP &&
          (cur.min_period == 0 || smp.t_low + smp.t_high < cur.min_period))
        cur.min_period = smp.t_low + smp.t_high;
    end
  endtask

  protected function void boundary_timing();
    realtime d = smp.t_sda - smp.t_rise;
    if (ev == I3C_EV_START)
      chk.check_rule(I3C_TIM_CBSR, d >= limits.cbsr - limits.eps, $sformatf(
                     "SCL high to Sr %0.2f ns", d));
    else if (ev == I3C_EV_STOP)
      chk.check_rule(I3C_TIM_CBP, d >= limits.cbp - limits.eps, $sformatf(
                     "SCL high to STOP %0.2f ns", d));
  endfunction

  // Decoding ------------------------------------------------------------------
  protected virtual task segment(bit after_start);
    bit         [63:0] v;
    int                got;
    i3c_phase_e        ph = after_start ? I3C_PH_OD : I3C_PH_PP;
    if (daa_open) ph = I3C_PH_PP;
    cur             = i3c_bus_seg::type_id::create("cur");
    cur.after_start = after_start;
    cur.t_start     = $realtime;
    bits(8, ph, v, got);
    if (got == 0) begin  // Sr followed by STOP
      cur = null;
      return;
    end
    if (got < 8 || ev != I3C_EV_BIT) begin
      cur.kind    = I3C_SEG_PRIVATE;
      cur.aborted = 1;
      finish();
      return;
    end
    cur.addr = v[7:1];
    cur.dir  = i3c_dir_e'(v[0]);
    bits(1, I3C_PH_OD, v, got);
    cur.ack = (got == 1) && !v[0];
    if (got == 0) begin
      cur.kind    = I3C_SEG_PRIVATE;
      cur.aborted = 1;
      finish();
      return;
    end
    if (daa_open) daa_round();
    else if (cur.addr == I3C_BCAST_ADDR && cur.dir == I3C_WRITE) broadcast();
    else if (ccc_open) direct();
    else if (after_start && cur.addr == I3C_HJ_ADDR && cur.dir == I3C_WRITE) begin
      cur.kind = I3C_SEG_HOT_JOIN;
      cur.dev  = null;
      to_boundary();
    end else begin
      cur.dev = bus_table.get_da(cur.addr);
      if (cur.dev != null) begin
        if (after_start && cur.dir == I3C_READ && start_da_read_is_ibi) begin
          cur.kind = I3C_SEG_IBI;
          if (cur.ack && !cur.dev.ibi_has_mdb()) to_boundary();
          else i3c_data();
        end else begin
          cur.kind = I3C_SEG_PRIVATE;
          i3c_data();
        end
      end else if (bus_table.by_sa.exists(cur.addr) || smp.t_high >= 250ns) begin
        cur.kind = I3C_SEG_I2C;
        if (bus_table.by_sa.exists(cur.addr)) cur.dev = bus_table.by_sa[cur.addr];
        i2c_data();
      end else begin
        cur.kind = I3C_SEG_PRIVATE;
        i3c_data();
      end
    end
    finish();
  endtask

  protected function void finish();
    if (cur == null) return;
    cur.t_end         = $realtime;
    cur.ended_by_stop = (ev == I3C_EV_STOP);
    ap.write(cur);
    `uvm_info("I3C_MON", cur.convert2string(), UVM_HIGH)
    cur = null;
  endfunction

  protected task to_boundary();
    bit [63:0] v;
    int        got;
    while (ev == I3C_EV_BIT) bits(1, I3C_PH_PP, v, got);
  endtask

  // I3C payload; dir decides the meaning of the ninth bit
  protected virtual task i3c_data();
    if (!cur.ack) begin
      to_boundary();
      return;
    end
    forever begin
      bit [63:0] v;
      int        got;
      bits(9, I3C_PH_PP, v, got);
      if (got == 0) return;
      if (got < 9) begin
        if (ev != I3C_EV_BIT) cur.aborted = 1;
        return;
      end
      cur.data.push_back(v[8:1]);
      cur.tbits.push_back(v[0]);
      if (cur.dir == I3C_WRITE) begin
        if (v[0] != i3c_odd_parity(v[8:1])) cur.parity_error = 1;
      end else begin
        if (!v[0]) begin
          cur.target_ended = 1;
          to_boundary();
          return;
        end
        if (ev != I3C_EV_BIT) begin
          cur.read_aborted = 1;
          return;
        end
      end
      if (ev != I3C_EV_BIT) return;
    end
  endtask

  protected virtual task i2c_data();
    if (!cur.ack) begin
      to_boundary();
      return;
    end
    forever begin
      bit [63:0] v;
      int        got;
      bits(9, I3C_PH_I2C, v, got);
      if (got == 0) return;
      if (got < 9) begin
        cur.aborted = 1;
        return;
      end
      cur.data.push_back(v[8:1]);
      cur.tbits.push_back(v[0]);
      if (ev != I3C_EV_BIT) return;
    end
  endtask

  protected virtual task broadcast();
    bit [63:0] v;
    int        got;
    ccc_open = 0;
    cur.kind = I3C_SEG_BCAST;
    if (!cur.ack) begin
      to_boundary();
      return;
    end
    bits(9, I3C_PH_PP, v, got);
    if (got == 0) return;
    cur.kind = I3C_SEG_CCC;
    if (got < 9) begin
      cur.aborted = 1;
      return;
    end
    cur.ccc = v[8:1];
    if (v[0] != i3c_odd_parity(v[8:1])) begin
      cur.parity_error = 1;
      to_boundary();
      return;
    end
    ccc = cur.ccc;
    if (ccc == CCC_ENTDAA) begin
      daa_open = 1;
      to_boundary();
      return;
    end
    if (i3c_ccc_is_enthdr(ccc)) begin
      in_hdr = 1;  // frame() skips to HDR exit
      return;
    end
    while (ev == I3C_EV_BIT) begin
      bits(9, I3C_PH_PP, v, got);
      if (got == 0) break;
      if (got < 9) begin
        cur.aborted = 1;
        break;
      end
      cur.data.push_back(v[8:1]);
      cur.tbits.push_back(v[0]);
      if (v[0] != i3c_odd_parity(v[8:1])) cur.parity_error = 1;
    end
    if (i3c_ccc_is_direct(ccc)) begin
      ccc_open     = 1;
      ccc_has_def  = (cur.data.size() > 0);
      ccc_def      = ccc_has_def ? cur.data[0] : 8'h00;
      cur.has_def  = ccc_has_def;
      cur.def_byte = ccc_def;
    end else if (!cur.parity_error && !cur.aborted) begin
      if (ccc == CCC_RSTDAA_B) bus_table.reset_da();
      if (ccc == CCC_SETAASA) bus_table.assign_all_static();
      if (ccc == CCC_RSTACT_B && cur.data.size() > 0) bus_table.note_rstact(null, cur.data[0]);
    end
  endtask

  protected virtual task direct();
    cur.kind     = I3C_SEG_CCC_DIRECT;
    cur.ccc      = ccc;
    cur.has_def  = ccc_has_def;
    cur.def_byte = ccc_def;
    if (ccc == CCC_SETDASA) begin
      if (bus_table.by_sa.exists(cur.addr)) cur.dev = bus_table.by_sa[cur.addr];
    end else begin
      cur.dev = bus_table.get_da(cur.addr);
    end
    i3c_data();
    if (cur.ack && cur.dev != null) begin
      if (ccc == CCC_RSTACT_D && cur.dir == I3C_WRITE && ccc_has_def)
        bus_table.note_rstact(cur.dev, ccc_def);
      if (ccc == CCC_GETSTATUS) bus_table.note_getstatus(cur.dev);
    end
    if (cur.ack && !cur.parity_error && !cur.aborted && cur.data.size() > 0) begin
      bit [6:0] da = cur.data[0][7:1];
      if (ccc inside {CCC_SETDASA, CCC_SETNEWDA}) begin
        check_new_da(da, ccc == CCC_SETNEWDA && da == cur.addr);
        if (ccc == CCC_SETDASA) bus_table.assign_from_sa(cur.addr, da);
        else bus_table.readdress(cur.addr, da);
      end
    end
  endtask

  protected function void check_new_da(bit [6:0] da, bit same);
    if (chk == null) return;
    chk.check_rule(I3C_DAA_DUPLICATE, same || !bus_table.by_da.exists(da), $sformatf(
                   "Dynamic address %02h assigned twice", da));
    if (cur.kind != I3C_SEG_DAA)
      chk.check_rule(I3C_DAA_RESERVED, !i3c_addr_is_reserved(da), $sformatf(
                     "Reserved address %02h assigned", da));
  endfunction

  protected virtual task daa_round();
    bit [63:0] v;
    int        got;
    cur.kind = I3C_SEG_DAA;
    if ({cur.addr, cur.dir} != {I3C_BCAST_ADDR, 1'b1} || !cur.ack) begin
      to_boundary();
      return;
    end
    bits(64, I3C_PH_OD, v, got);
    if (got < 64) begin
      cur.aborted = 1;
      return;
    end
    {cur.pid, cur.bcr, cur.dcr} = v;
    bits(8, I3C_PH_OD, v, got);
    if (got < 8) begin
      cur.aborted = 1;
      return;
    end
    cur.da           = v[7:1];
    cur.parity_error = (v[0] != i3c_odd_parity({1'b0, v[7:1]}));
    bits(1, I3C_PH_OD, v, got);
    cur.da_ack = (got == 1) && !v[0];
    if (cur.da_ack) begin
      check_new_da(cur.da, 0);
      bus_table.assign_from_daa(cur.pid, cur.bcr, cur.dcr, cur.da);
      cur.dev = bus_table.get_da(cur.da);
    end
    to_boundary();
  endtask
endclass
