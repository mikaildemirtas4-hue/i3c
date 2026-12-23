//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_reg_adapter.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Front door for the UVM register layer. A register access is
//                one item: offset write, then data write or repeated START
//                and data read. Set addr to the dynamic address, or use_i2c
//                and a static address, before the first access.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_reg_adapter extends uvm_reg_adapter;
  bit          [6:0] addr;
  bit                use_i2c      = 0;
  bit                use_7e       = 1;
  int unsigned       offset_bytes = 1;
  bit                big_endian   = 0;  // data byte order for multi-byte registers

  `uvm_object_utils(i3c_reg_adapter)

  function new(string name = "i3c_reg_adapter");
    super.new(name);
    supports_byte_enable = 0;
    provides_responses   = 0;
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    i3c_item     it = i3c_item::type_id::create("reg_item");
    i3c_byte_q   d;
    int unsigned n = (rw.n_bits + 7) / 8;
    it.op     = use_i2c ? I3C_OP_I2C : I3C_OP_PRIVATE;
    it.use_7e = use_7e;
    for (int i = int'(offset_bytes) - 1; i >= 0; i--) d.push_back(8'(rw.addr >> (8 * i)));
    if (rw.kind == UVM_WRITE) begin
      for (int i = 0; i < int'(n); i++)
      d.push_back(8'(rw.data >> (8 * (big_endian ? int'(n) - 1 - i : i))));
      it.segs.push_back(i3c_seg::wr(addr, d));
    end else begin
      it.segs.push_back(i3c_seg::wr(addr, d));
      it.segs.push_back(i3c_seg::rd(addr, n));
    end
    return it;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    i3c_item it;
    i3c_seg  s;
    if (!$cast(it, bus_item)) begin
      `uvm_fatal("I3C_REG", "bus_item is not an i3c_item")
      return;
    end
    rw.status = (it.status == I3C_ST_OK) ? UVM_IS_OK : UVM_NOT_OK;
    s         = it.segs[it.segs.size()-1];
    rw.kind   = (s.dir == I3C_READ) ? UVM_READ : UVM_WRITE;
    if (rw.kind == UVM_READ) begin
      rw.data = 0;
      foreach (s.data[i])
      rw.data |= uvm_reg_data_t'(s.data[i]) << (8 * (big_endian ? s.data.size() - 1 - i : i));
    end
  endfunction
endclass
