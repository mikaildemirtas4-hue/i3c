//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_scoreboard.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Compares three independent views of every finished frame:
//                controller item, monitor and target model. Checks device
//                answers against the announced i3c_device_cfg: identity
//                registers, length limits and, if enabled, register
//                contents. A view that does not exist because that side is a
//                design under test is skipped.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

`uvm_analysis_imp_decl(_i3c_bus)
`uvm_analysis_imp_decl(_i3c_frame)
`uvm_analysis_imp_decl(_i3c_ctl)
`uvm_analysis_imp_decl(_i3c_tgt)

class i3c_scoreboard extends uvm_scoreboard;
  uvm_analysis_imp_i3c_bus #(i3c_bus_seg, i3c_scoreboard) bus_imp;
  uvm_analysis_imp_i3c_frame #(int, i3c_scoreboard) frame_imp;
  uvm_analysis_imp_i3c_ctl #(i3c_item, i3c_scoreboard) ctl_imp;
  uvm_analysis_imp_i3c_tgt #(i3c_bus_seg, i3c_scoreboard) tgt_imp;

  i3c_env_cfg cfg;
  bit enabled = 1;  // 0: discard frames, e.g. around a pin reset

  int unsigned n_items, n_segments, n_target, n_identity, n_memory, n_mismatch;

  protected i3c_bus_seg bus_q[$];
  protected i3c_item ctl_q[$];
  protected i3c_bus_seg tgt_q[$];
  protected event frame_done;
  protected int frames_seen = 0, frames_checked = 0;

  // Register model per device
  protected bit [7:0] mem[i3c_device_cfg][int unsigned];
  protected int unsigned ptr[i3c_device_cfg];
  protected bit [15:0] mwl[i3c_device_cfg];
  protected bit [15:0] mrl[i3c_device_cfg];

  `uvm_component_utils(i3c_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    bus_imp   = new("bus_imp", this);
    frame_imp = new("frame_imp", this);
    ctl_imp   = new("ctl_imp", this);
    tgt_imp   = new("tgt_imp", this);
  endfunction

  virtual function void write_i3c_bus(i3c_bus_seg t);
    bus_q.push_back(t);
  endfunction
  virtual function void write_i3c_ctl(i3c_item t);
    i3c_item c = new("copy");
    c.copy(t);  // the sequence may reuse its item
    ctl_q.push_back(c);
  endfunction
  virtual function void write_i3c_tgt(i3c_bus_seg t);
    tgt_q.push_back(t);
  endfunction
  virtual function void write_i3c_frame(int t);
    frames_seen++;
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      wait (frames_seen > frames_checked);
      #1ns;  // let every view reach the end of the frame
      frames_checked = frames_seen;
      compare_frame();
    end
  endtask

  protected virtual function void compare_frame();
    i3c_bus_seg seen[$];
    seen = bus_q;
    bus_q.delete();
    if (!enabled) begin
      tgt_q.delete();
      ctl_q.delete();
      return;
    end
    n_segments += seen.size();
    foreach (seen[i]) check_device(seen[i]);
    if (cfg.tgt.size() > 0) compare_targets(seen);
    tgt_q.delete();
    if (ctl_q.size() > 0) compare_controller(seen);
    ctl_q.delete();
  endfunction

  protected function void mismatch(string id, string msg);
    n_mismatch++;
    `uvm_error(id, msg)
  endfunction

  // Controller view -----------------------------------------------------------
  protected virtual function void compare_controller(i3c_bus_seg seen[$]);
    i3c_bus_seg want[$], got[$];
    foreach (ctl_q[i]) begin
      n_items++;
      if (!expected_segments(ctl_q[i], want)) return;
    end
    foreach (seen[i])
    if (seen[i].kind != I3C_SEG_BCAST && !(seen[i].kind == I3C_SEG_DAA && !seen[i].da_ack))
      got.push_back(seen[i]);
    if (want.size() != got.size()) begin
      mismatch("I3C_SB_CTL", $sformatf(
               "Controller sent %0d segments, monitor saw %0d", want.size(), got.size()));
      foreach (want[i]) `uvm_info("I3C_SB_CTL", {"sent ", want[i].convert2string()}, UVM_LOW)
      foreach (got[i]) `uvm_info("I3C_SB_CTL", {"seen ", got[i].convert2string()}, UVM_LOW)
      return;
    end
    foreach (want[i])
    if (!same(want[i], got[i]))
      mismatch("I3C_SB_CTL", {"sent ", want[i].convert2string(), " / seen ", got[i].convert2string()
               });
  endfunction

  // Appends the segments an item must produce. Returns 0 if the item contains
  // header or code errors, whose decoding is not defined.
  protected virtual function bit expected_segments(i3c_item it, ref i3c_bus_seg want[$]);
    i3c_bus_seg s;
    if (it.err_bcast_en || it.err_ccc_parity || it.err_daa_hdr_round >= 0) return 0;
    if (it.status == I3C_ST_BCAST_NACK) return 0;
    foreach (it.events[i]) begin
      s = new("want");
      s.kind = (it.events[i].kind == I3C_REQ_IBI) ? I3C_SEG_IBI : I3C_SEG_HOT_JOIN;
      s.addr = it.events[i].addr;
      s.dir = (it.events[i].kind == I3C_REQ_IBI) ? I3C_READ : I3C_WRITE;
      s.ack = it.events[i].acked;
      s.data = it.events[i].payload;
      want.push_back(s);
    end
    case (it.op)
      I3C_OP_CCC_BCAST, I3C_OP_CCC_DIRECT, I3C_OP_ENTDAA: begin
        s = new("want");
        s.kind = I3C_SEG_CCC;
        s.addr = I3C_BCAST_ADDR;
        s.dir = I3C_WRITE;
        s.ack = 1;
        s.ccc = (it.op == I3C_OP_ENTDAA) ? CCC_ENTDAA : it.ccc;
        if (it.has_def) s.data.push_back(it.def_byte);
        foreach (it.ccc_data[i]) s.data.push_back(it.ccc_data[i]);
        want.push_back(s);
      end
      I3C_OP_HDR_EXIT, I3C_OP_TARGET_RESET: begin
        s = new("want");
        s.kind = (it.op == I3C_OP_HDR_EXIT) ? I3C_SEG_HDR_EXIT : I3C_SEG_TARGET_RESET;
        want.push_back(s);
      end
      default: ;
    endcase
    foreach (it.segs[i]) begin
      s = new("want");
      s.kind = (it.op == I3C_OP_I2C) ? I3C_SEG_I2C :
               (it.op == I3C_OP_PRIVATE) ? I3C_SEG_PRIVATE : I3C_SEG_CCC_DIRECT;
      s.addr = it.segs[i].addr;
      s.dir = it.segs[i].dir;
      s.ack = it.segs[i].ack;
      s.ccc = it.ccc;
      if (s.ack) begin
        for (int k = 0; k < int'(it.segs[i].n_bytes); k++) s.data.push_back(it.segs[i].data[k]);
      end
      want.push_back(s);
    end
    foreach (it.daa_found[i]) begin
      s = new("want");
      s.kind = I3C_SEG_DAA;
      s.addr = I3C_BCAST_ADDR;
      s.dir = I3C_READ;
      s.ack = 1;
      s.pid = it.daa_found[i].pid;
      s.bcr = it.daa_found[i].bcr;
      s.dcr = it.daa_found[i].dcr;
      s.da = it.daa_found[i].da;
      s.da_ack = 1;
      want.push_back(s);
    end
    return 1;
  endfunction

  protected virtual function bit same(i3c_bus_seg a, i3c_bus_seg b);
    if (a.kind != b.kind) begin
      // A refused header carries no information about I2C or I3C use
      if (a.ack || b.ack || !(a.kind inside {I3C_SEG_I2C, I3C_SEG_PRIVATE}) ||
          !(b.kind inside {I3C_SEG_I2C, I3C_SEG_PRIVATE}))
        return 0;
    end
    if (a.kind inside {I3C_SEG_HDR_EXIT, I3C_SEG_TARGET_RESET}) return 1;
    if (a.addr != b.addr || a.dir != b.dir || a.ack != b.ack) return 0;
    if (a.kind == I3C_SEG_DAA)
      return a.pid == b.pid && a.bcr == b.bcr && a.dcr == b.dcr && a.da == b.da;
    if (a.kind == I3C_SEG_CCC && a.ccc != b.ccc) return 0;
    if (a.data.size() != b.data.size()) return 0;
    foreach (a.data[i]) if (a.data[i] != b.data[i]) return 0;
    return 1;
  endfunction

  // Target view ---------------------------------------------------------------
  protected virtual function void compare_targets(i3c_bus_seg seen[$]);
    foreach (cfg.tgt[k]) begin
      i3c_bus_seg a[$], b[$];
      foreach (seen[i])
      if (seen[i].dev == cfg.tgt[k].dev && comparable(seen[i])) a.push_back(seen[i]);
      foreach (tgt_q[i])
      if (tgt_q[i].dev == cfg.tgt[k].dev && comparable(tgt_q[i])) b.push_back(tgt_q[i]);
      if (a.size() != b.size()) begin
        mismatch("I3C_SB_TGT", $sformatf(
                 "Target %0d took part in %0d segments, monitor saw %0d", k, b.size(), a.size()));
        continue;
      end
      foreach (a[i]) begin
        n_target++;
        if (!same(a[i], b[i]))
          mismatch("I3C_SB_TGT", {
                   "seen ", a[i].convert2string(), " / target ", b[i].convert2string()});
      end
    end
  endfunction

  protected function bit comparable(i3c_bus_seg s);
    return s.ack && !s.parity_error && !s.aborted &&
           (s.kind inside {I3C_SEG_PRIVATE, I3C_SEG_I2C, I3C_SEG_CCC_DIRECT});
  endfunction

  // Device answers ------------------------------------------------------------
  protected virtual function void check_device(i3c_bus_seg s);
    if (s.kind == I3C_SEG_CCC && !i3c_ccc_is_direct(s.ccc) && !s.parity_error && !s.aborted) begin
      foreach (cfg.known[i]) track_limits(cfg.known[i], s.ccc, s.data);
      return;
    end
    if (s.kind == I3C_SEG_TARGET_RESET) begin
      foreach (s.reset_devs[i]) device_was_reset(s.reset_devs[i]);
      return;
    end
    if (s.dev == null || !s.ack || s.parity_error || s.aborted) return;
    if (s.kind == I3C_SEG_DAA && s.da_ack && s.dev.check_identity) begin
      n_identity++;
      if (s.bcr != s.dev.bcr || s.dcr != s.dev.dcr)
        mismatch("I3C_SB_ID", $sformatf(
                 "ENTDAA pid=%012h: BCR/DCR %02h/%02h, expected %02h/%02h",
                 s.pid,
                 s.bcr,
                 s.dcr,
                 s.dev.bcr,
                 s.dev.dcr
                 ));
    end
    if (s.kind == I3C_SEG_CCC_DIRECT) begin
      if (s.dir == I3C_WRITE) track_limits(s.dev, s.ccc & 8'h7F, s.data);
      else if (s.dev.check_identity && !s.read_aborted) check_get(s);
    end
    if (s.dev.check_memory && s.kind inside {I3C_SEG_PRIVATE, I3C_SEG_I2C}) check_memory(s);
  endfunction

  // Limits return to their power-up values. Register contents are kept, because
  // a reset of the I3C side need not clear the application.
  function void device_was_reset(i3c_device_cfg d);
    mwl.delete(d);
    mrl.delete(d);
  endfunction

  protected function void track_limits(i3c_device_cfg d, bit [7:0] code, i3c_byte_q q);
    if (code == CCC_SETMWL_B && q.size() >= 2) mwl[d] = {q[0], q[1]};
    if (code == CCC_SETMRL_B && q.size() >= 2) mrl[d] = {q[0], q[1]};
  endfunction

  protected virtual function void check_get(i3c_bus_seg s);
    i3c_byte_q want;
    bit [15:0] l;
    case (s.ccc)
      CCC_GETPID: for (int i = 5; i >= 0; i--) want.push_back(s.dev.pid[8*i+:8]);
      CCC_GETBCR: want.push_back(s.dev.bcr);
      CCC_GETDCR: want.push_back(s.dev.dcr);
      CCC_GETMWL: begin
        l = mwl.exists(s.dev) ? mwl[s.dev] : s.dev.mwl;
        want.push_back(l[15:8]);
        want.push_back(l[7:0]);
      end
      CCC_GETMRL: begin
        l = mrl.exists(s.dev) ? mrl[s.dev] : s.dev.mrl;
        want.push_back(l[15:8]);
        want.push_back(l[7:0]);
      end
      default: return;
    endcase
    n_identity++;
    foreach (want[i])
    if (i >= s.data.size() || s.data[i] != want[i]) begin
      mismatch("I3C_SB_ID", $sformatf(
               "CCC %02h of %02h returned [%s], expected [%s]",
               s.ccc,
               s.addr,
               i3c_q2s(
                   s.data
               ),
               i3c_q2s(
                   want
               )
               ));
      return;
    end
  endfunction

  protected virtual function void check_memory(i3c_bus_seg s);
    i3c_device_cfg d = s.dev;
    int unsigned   n = d.reg_addr_bytes;
    int unsigned   mask = (n >= 4) ? 32'hFFFF_FFFF : ((32'd1 << (8 * n)) - 1);
    if (!ptr.exists(d)) ptr[d] = 0;
    if (s.dir == I3C_WRITE) begin
      foreach (s.data[i]) begin
        if (i < n) ptr[d] = (i == 0) ? {24'h0, s.data[0]} : ((ptr[d] << 8) | {24'h0, s.data[i]});
        else begin
          mem[d][ptr[d]] = s.data[i];
          ptr[d] = (ptr[d] + 1) & mask;
        end
      end
    end else begin
      foreach (s.data[i]) begin
        if (mem.exists(d) && mem[d].exists(ptr[d])) begin
          n_memory++;
          if (mem[d][ptr[d]] != s.data[i])
            mismatch("I3C_SB_MEM", $sformatf(
                     "Register %0h of %02h reads %02h, expected %02h",
                     ptr[d],
                     s.addr,
                     s.data[i],
                     mem[d][ptr[d]]
                     ));
        end
        ptr[d] = (ptr[d] + 1) & mask;
      end
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("I3C_SB", $sformatf(
              {
                "items=%0d segments=%0d target_compares=%0d ",
                "identity_checks=%0d memory_checks=%0d mismatches=%0d"
              },
              n_items,
              n_segments,
              n_target,
              n_identity,
              n_memory,
              n_mismatch
              ), UVM_LOW)
  endfunction
endclass
