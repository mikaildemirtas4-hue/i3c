//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_seq_lib.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Sequence library. Controller sequences run on
//                i3c_controller_sequencer, target sequences on
//                i3c_target_sequencer.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_controller_base_seq extends uvm_sequence #(i3c_item);
  i3c_item it;  // last item, holds the result

  `uvm_object_utils(i3c_controller_base_seq)

  function new(string name = "i3c_controller_base_seq");
    super.new(name);
  endfunction

  // Creates the item before start_item, so that callers can change it
  function i3c_item make(i3c_op_e op);
    it    = i3c_item::type_id::create("it");
    it.op = op;
    return it;
  endfunction

  task send();
    start_item(it);
    finish_item(it);
  endtask

  // Convenience tasks ---------------------------------------------------------
  task priv_write(bit [6:0] addr, i3c_byte_q data, bit use_7e = 1);
    void'(make(I3C_OP_PRIVATE));
    it.use_7e = use_7e;
    it.segs.push_back(i3c_seg::wr(addr, data));
    send();
  endtask

  task priv_read(bit [6:0] addr, int unsigned len, output i3c_byte_q data);
    void'(make(I3C_OP_PRIVATE));
    it.segs.push_back(i3c_seg::rd(addr, len));
    send();
    data = it.segs[0].data;
  endtask

  // Offset write, Sr, read
  task reg_read(bit [6:0] addr, i3c_byte_q offset, int unsigned len, output i3c_byte_q data,
                input bit i2c = 0, input bit use_7e = 1);
    void'(make(i2c ? I3C_OP_I2C : I3C_OP_PRIVATE));
    it.use_7e = use_7e;
    it.segs.push_back(i3c_seg::wr(addr, offset));
    it.segs.push_back(i3c_seg::rd(addr, len));
    send();
    data = it.segs[1].data;
  endtask

  task i2c_write(bit [6:0] addr, i3c_byte_q data, bit use_7e = 0);
    void'(make(I3C_OP_I2C));
    it.use_7e = use_7e;
    it.segs.push_back(i3c_seg::wr(addr, data));
    send();
  endtask

  task ccc_broadcast(bit [7:0] code, i3c_byte_q data = {});
    void'(make(I3C_OP_CCC_BCAST));
    it.ccc      = code;
    it.ccc_data = data;
    send();
  endtask

  task ccc_set(bit [7:0] code, bit [6:0] addr, i3c_byte_q data);
    void'(make(I3C_OP_CCC_DIRECT));
    it.ccc = code;
    it.segs.push_back(i3c_seg::wr(addr, data));
    send();
  endtask

  task ccc_get(bit [7:0] code, bit [6:0] addr, int unsigned len, output i3c_byte_q data);
    void'(make(I3C_OP_CCC_DIRECT));
    it.ccc = code;
    it.segs.push_back(i3c_seg::rd(addr, len));
    send();
    data = it.segs[0].data;
  endtask

  // Target reset with a chosen action: 0 none, 1 peripheral, 2 whole target.
  // RSTACT is valid until the next START, so the pattern follows in one frame.
  task target_reset(bit [7:0] action);
    void'(make(I3C_OP_CCC_BCAST));
    it.ccc     = CCC_RSTACT_B;
    it.no_stop = 1;
    it.ccc_data.push_back(action);
    send();
    simple(I3C_OP_TARGET_RESET);
  endtask

  task entdaa();
    void'(make(I3C_OP_ENTDAA));
    send();
  endtask

  task simple(i3c_op_e op);
    void'(make(op));
    send();
  endtask
endclass

// Resets addresses and assigns new ones to everything on the bus
class i3c_bus_init_seq extends i3c_controller_base_seq;
  bit use_setaasa = 0;  // give static addresses to static devices first
  `uvm_object_utils(i3c_bus_init_seq)
  function new(string name = "i3c_bus_init_seq");
    super.new(name);
  endfunction
  virtual task body();
    ccc_broadcast(CCC_RSTDAA_B);
    if (use_setaasa) ccc_broadcast(CCC_SETAASA);
    entdaa();
  endtask
endclass

class i3c_private_write_seq extends i3c_controller_base_seq;
  rand bit          [6:0] addr;
  rand int unsigned       len;
  rand bit                use_7e;
  i3c_byte_q              data;  // filled at random when empty
  constraint len_c {len inside {[1 : 32]};}
  constraint hdr_7e_c {soft use_7e == 1;}
  `uvm_object_utils(i3c_private_write_seq)
  function new(string name = "i3c_private_write_seq");
    super.new(name);
  endfunction
  virtual task body();
    if (data.size() == 0) repeat (len) data.push_back(8'($urandom));
    priv_write(addr, data, use_7e);
  endtask
endclass

class i3c_private_read_seq extends i3c_controller_base_seq;
  rand bit          [6:0] addr;
  rand int unsigned       len;
  i3c_byte_q              data;
  constraint len_c {len inside {[1 : 32]};}
  `uvm_object_utils(i3c_private_read_seq)
  function new(string name = "i3c_private_read_seq");
    super.new(name);
  endfunction
  virtual task body();
    priv_read(addr, len, data);
  endtask
endclass

// Reads every identity register of one target
class i3c_identify_seq extends i3c_controller_base_seq;
  bit [ 6:0] addr;
  bit [47:0] pid;
  bit [ 7:0] bcr,  dcr;
  bit [15:0] mwl,  mrl, status;
  `uvm_object_utils(i3c_identify_seq)
  function new(string name = "i3c_identify_seq");
    super.new(name);
  endfunction
  virtual task body();
    i3c_byte_q d;
    ccc_get(CCC_GETPID, addr, 6, d);
    pid = 0;
    foreach (d[i]) pid = {pid[39:0], d[i]};
    ccc_get(CCC_GETBCR, addr, 1, d);
    if (d.size() > 0) bcr = d[0];
    ccc_get(CCC_GETDCR, addr, 1, d);
    if (d.size() > 0) dcr = d[0];
    ccc_get(CCC_GETMWL, addr, 2, d);
    if (d.size() > 1) mwl = {d[0], d[1]};
    ccc_get(CCC_GETMRL, addr, 3, d);
    if (d.size() > 1) mrl = {d[0], d[1]};
    ccc_get(CCC_GETSTATUS, addr, 2, d);
    if (d.size() > 1) status = {d[0], d[1]};
  endtask
endclass

// Random legal traffic to a set of dynamic addresses
class i3c_random_traffic_seq extends i3c_controller_base_seq;
  bit          [6:0] da       [$];  // I3C targets
  bit          [6:0] i2c_sa   [$];  // legacy I2C targets
  int unsigned       n_items                              = 50;
  int unsigned       max_bytes                            = 40;
  `uvm_object_utils(i3c_random_traffic_seq)
  function new(string name = "i3c_random_traffic_seq");
    super.new(name);
  endfunction

  function i3c_byte_q bytes(int unsigned n);
    i3c_byte_q q;
    repeat (n) q.push_back(8'($urandom));
    return q;
  endfunction

  virtual task body();
    repeat (n_items) begin
      bit [6:0] a = da[$urandom_range(da.size()-1)];
      int unsigned n = ($urandom_range(
          3
      ) == 0) ? $urandom_range(
          max_bytes, 1
      ) : $urandom_range(
          6, 1
      );
      int unsigned k = $urandom_range(99);
      if (k < 30) begin  // register write
        void'(make(I3C_OP_PRIVATE));
        it.segs.push_back(i3c_seg::wr(a, bytes(n + 1)));
      end else if (k < 65) begin  // register read
        void'(make(I3C_OP_PRIVATE));
        it.segs.push_back(i3c_seg::wr(a, bytes(1)));
        it.segs.push_back(i3c_seg::rd(a, n));
      end else if (k < 75) begin  // several targets in a frame
        void'(make(I3C_OP_PRIVATE));
        repeat ($urandom_range(
            4, 2
        )) begin
          a = da[$urandom_range(da.size()-1)];
          if ($urandom_range(1)) it.segs.push_back(i3c_seg::rd(a, $urandom_range(5, 1)));
          else it.segs.push_back(i3c_seg::wr(a, bytes($urandom_range(5, 1))));
        end
      end else if (k < 90 || i2c_sa.size() == 0) begin  // identity over several targets
        bit [7:0] codes[4] = '{CCC_GETPID, CCC_GETBCR, CCC_GETDCR, CCC_GETSTATUS};
        void'(make(I3C_OP_CCC_DIRECT));
        it.ccc = codes[$urandom_range(3)];
        foreach (da[i]) it.segs.push_back(i3c_seg::rd(da[i], 6));
      end else begin
        void'(make(I3C_OP_I2C));
        it.use_7e = 1'($urandom);
        it.segs.push_back(i3c_seg::wr(i2c_sa[$urandom_range(i2c_sa.size()-1)], bytes(n + 1)));
      end
      if (it.op == I3C_OP_PRIVATE && it.segs[0].dir == I3C_WRITE) it.use_7e = 1'($urandom);
      it.no_stop = ($urandom_range(4) == 0);
      send();
    end
    simple(I3C_OP_BUS_CHECK);  // closes an open frame
  endtask
endclass

// Target side ------------------------------------------------------------------
class i3c_target_request_seq extends uvm_sequence #(i3c_target_req);
  i3c_req_kind_e kind         = I3C_REQ_IBI;
  i3c_byte_q     payload;
  bit            passive_only = 0;
  i3c_target_req req_item;
  `uvm_object_utils(i3c_target_request_seq)
  function new(string name = "i3c_target_request_seq");
    super.new(name);
  endfunction
  virtual task body();
    req_item              = i3c_target_req::type_id::create("req_item");
    req_item.kind         = kind;
    req_item.payload      = payload;
    req_item.passive_only = passive_only;
    start_item(req_item);
    finish_item(req_item);
  endtask
endclass
