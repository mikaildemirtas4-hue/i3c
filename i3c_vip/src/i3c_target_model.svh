//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_target_model.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : State and application of the target model. i3c_target_app
//                answers private transfers, i3c_target_state holds what CCCs
//                and errors change.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// Application behind a target. The default is a register file with an
// auto-incrementing pointer: the first reg_addr_bytes bytes of a write set the
// pointer. Extend it and use a factory override for other behavior.
class i3c_target_app extends uvm_object;
  bit          [7:0] mem[int unsigned];
  int unsigned       addr_bytes         = 1;
  bit                auto_inc           = 1;
  int unsigned       ptr;
  int unsigned       wr_idx;
  // Bytes returned per read before the target ends it. 0: follow MRL only
  int unsigned       read_len           = 0;

  `uvm_object_utils(i3c_target_app)

  function new(string name = "i3c_target_app");
    super.new(name);
  endfunction

  virtual function void reset();
    ptr    = 0;
    wr_idx = 0;
  endfunction

  // Start of a write segment. Return 0 to refuse the address.
  virtual function bit write_begin();
    wr_idx = 0;
    return 1;
  endfunction

  // One received byte. The return value is the I2C acknowledge.
  virtual function bit write_byte(bit [7:0] d);
    if (wr_idx < addr_bytes) begin
      ptr = (wr_idx == 0) ? {24'h0, d} : ((ptr << 8) | {24'h0, d});
    end else begin
      mem[ptr] = d;
      if (auto_inc) ptr = next_ptr(ptr);
    end
    wr_idx++;
    return 1;
  endfunction

  // Start of a read segment. Return 0 to refuse the address.
  virtual function bit read_begin();
    return 1;
  endfunction

  // Value of read byte number idx. last ends the read (I3C only).
  virtual function void read_byte(int unsigned idx, output bit [7:0] d, output bit last);
    d    = mem.exists(ptr) ? mem[ptr] : 8'h00;
    last = (read_len != 0) && (idx + 1 >= read_len);
  endfunction

  // The controller took byte idx
  virtual function void read_done(int unsigned idx);
    if (auto_inc) ptr = next_ptr(ptr);
  endfunction

  virtual function int unsigned next_ptr(int unsigned p);
    int unsigned mask = (addr_bytes >= 4) ? 32'hFFFF_FFFF : ((32'd1 << (8 * addr_bytes)) - 1);
    return (p + 1) & mask;
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_target_state : protocol state of a target, visible to tests
//------------------------------------------------------------------------------
class i3c_target_state extends uvm_object;
  bit                 da_valid;
  bit          [ 6:0] da;
  bit                 ibi_en;
  bit                 hj_en;
  bit                 cr_en;
  bit          [ 1:0] activity;
  bit          [15:0] mwl;
  bit          [15:0] mrl;
  bit          [ 7:0] ibi_max;
  bit                 protocol_error;  // GETSTATUS bit 5, cleared by the read
  bit          [ 3:0] pending_int;
  bit                 in_hdr;  // ignore the bus until HDR exit
  bit                 rstact_valid;
  bit          [ 7:0] rstact;
  bit                 escalate;  // previous reset pattern was a default one
  // Statistics for tests
  int unsigned        te_count                                                [7];  // TE0 .. TE6
  int unsigned        periph_resets;
  int unsigned        chip_resets;
  int unsigned        hdr_exits;

  `uvm_object_utils(i3c_target_state)

  function new(string name = "i3c_target_state");
    super.new(name);
  endfunction

  function void reset(i3c_agent_cfg cfg);
    da_valid = 0;
    da = 0;
    ibi_en = cfg.ibi_enabled_at_reset;
    hj_en = cfg.hj_enabled_at_reset;
    cr_en = 1;
    activity = 0;
    mwl = cfg.dev.mwl;
    mrl = cfg.dev.mrl;
    ibi_max = cfg.dev.ibi_max;
    protocol_error = 0;
    pending_int = 0;
    in_hdr = 0;
    rstact_valid = 0;
    rstact = 0;
    escalate = 0;
  endfunction
endclass
