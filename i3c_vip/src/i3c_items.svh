//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_items.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Transaction classes: segments and operations of the
//                controller, requests of a target, decoded bus segments of
//                the monitor.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// One address header and its data
class i3c_seg extends uvm_object;
  bit [6:0] addr;
  i3c_dir_e dir;
  i3c_byte_q data;  // write data, or read data after completion
  int unsigned rd_len = 0;  // read: controller stops after this many bytes

  // Fault injection
  int err_parity_idx = -1;  // wrong T-bit on this write byte

  // Result
  bit ack;
  int unsigned n_bytes;  // bytes transferred
  bit target_ended;  // read ended by the target (T = 0)
  bit data_nack;  // I2C write byte refused

  `uvm_object_utils(i3c_seg)

  function new(string name = "i3c_seg");
    super.new(name);
  endfunction

  static function i3c_seg wr(bit [6:0] a, i3c_byte_q d);
    i3c_seg s = new("wr");
    s.addr = a;
    s.dir  = I3C_WRITE;
    s.data = d;
    return s;
  endfunction

  static function i3c_seg rd(bit [6:0] a, int unsigned len);
    i3c_seg s = new("rd");
    s.addr   = a;
    s.dir    = I3C_READ;
    s.rd_len = len;
    return s;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    i3c_seg r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) return;
    addr = r.addr;
    dir = r.dir;
    data = r.data;
    rd_len = r.rd_len;
    err_parity_idx = r.err_parity_idx;
    ack = r.ack;
    n_bytes = r.n_bytes;
    target_ended = r.target_ended;
    data_nack = r.data_nack;
  endfunction

  virtual function string convert2string();
    return $sformatf("%02h/%s %s [%s]", addr, dir == I3C_READ ? "R" : "W", ack ? "ACK" : "NACK",
                     i3c_q2s(data));
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_event_info : IBI or hot-join accepted or refused by the controller
//------------------------------------------------------------------------------
class i3c_event_info extends uvm_sequence_item;
  i3c_req_kind_e       kind;
  bit            [6:0] addr;
  bit                  acked;
  i3c_byte_q           payload;  // mandatory data byte first

  `uvm_object_utils(i3c_event_info)

  function new(string name = "i3c_event_info");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    i3c_event_info r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) return;
    kind = r.kind;
    addr = r.addr;
    acked = r.acked;
    payload = r.payload;
  endfunction

  virtual function string convert2string();
    return $sformatf("%s addr=%02h %s payload=[%s]", kind.name(), addr, acked ? "ACK" : "NACK",
                     i3c_q2s(payload));
  endfunction
endclass

typedef struct {
  bit [47:0] pid;
  bit [7:0]  bcr;
  bit [7:0]  dcr;
  bit [6:0]  da;
  bit        acked;
} i3c_daa_entry_t;

//------------------------------------------------------------------------------
// i3c_item : one controller operation, from START to STOP
//------------------------------------------------------------------------------
class i3c_item extends uvm_sequence_item;
  i3c_op_e op = I3C_OP_PRIVATE;
  bit use_7e = 1;  // private/I2C: start with 7'h7E/W, Sr
  bit no_stop = 0;  // keep the frame open, next item uses Sr
  i3c_seg segs[$];

  // CCC
  bit [7:0] ccc;
  bit has_def = 0;  // defining byte present
  bit [7:0] def_byte;
  i3c_byte_q ccc_data;  // broadcast payload

  // ENTDAA: addresses to hand out; empty means allocate automatically
  bit [6:0] daa_addrs[$];
  int unsigned daa_max = 0;  // stop after this many devices, 0 = all

  // Fault injection
  bit err_bcast_en = 0;  // replace the first 7'h7E/W header
  bit [7:0] err_bcast_hdr = 8'h00;
  bit err_ccc_parity = 0;  // wrong T-bit on the CCC code
  bit err_def_parity = 0;  // wrong T-bit on the first broadcast byte
  int err_daa_parity_round = -1;  // wrong parity on assigned address
  int err_daa_hdr_round = -1;  // wrong header instead of 7'h7E/R
  bit [7:0] err_daa_hdr = 8'hFC;  // the header sent in that round
  bit err_daa_continue = 0;  // go on with the next round instead of STOP

  // Result
  i3c_status_e status;
  bit bcast_ack;
  i3c_daa_entry_t daa_found[$];
  i3c_event_info events[$];  // events served while this item ran

  `uvm_object_utils(i3c_item)

  function new(string name = "i3c_item");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    i3c_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) return;
    op = r.op;
    use_7e = r.use_7e;
    no_stop = r.no_stop;
    ccc = r.ccc;
    has_def = r.has_def;
    def_byte = r.def_byte;
    ccc_data = r.ccc_data;
    daa_addrs = r.daa_addrs;
    daa_max = r.daa_max;
    err_bcast_en = r.err_bcast_en;
    err_bcast_hdr = r.err_bcast_hdr;
    err_ccc_parity = r.err_ccc_parity;
    err_def_parity = r.err_def_parity;
    err_daa_parity_round = r.err_daa_parity_round;
    err_daa_hdr_round = r.err_daa_hdr_round;
    err_daa_hdr = r.err_daa_hdr;
    err_daa_continue = r.err_daa_continue;
    status = r.status;
    bcast_ack = r.bcast_ack;
    daa_found = r.daa_found;
    segs.delete();
    foreach (r.segs[i]) begin
      i3c_seg s = new("seg");
      s.copy(r.segs[i]);
      segs.push_back(s);
    end
    events.delete();
    foreach (r.events[i]) events.push_back(r.events[i]);
  endfunction

  virtual function string convert2string();
    string s = $sformatf("%s", op.name());
    if (op == I3C_OP_CCC_BCAST || op == I3C_OP_CCC_DIRECT)
      s = {
        s,
        $sformatf(" ccc=%02h", ccc),
        has_def ? $sformatf("/%02h", def_byte) : "",
        $sformatf(" [%s]", i3c_q2s(ccc_data))
      };
    foreach (segs[i]) s = {s, " | ", segs[i].convert2string()};
    foreach (daa_found[i])
    s = {s, $sformatf(" | pid=%012h da=%02h", daa_found[i].pid, daa_found[i].da)};
    return {s, " -> ", status.name()};
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_target_req : bus request raised by a target
//------------------------------------------------------------------------------
class i3c_target_req extends uvm_sequence_item;
  i3c_req_kind_e kind                                                  = I3C_REQ_IBI;
  i3c_byte_q     payload;  // mandatory data byte first
  // Join an arbitration that the controller starts, never pull SDA low itself
  bit            passive_only                                          = 0;

  // Result
  bit            acked;
  bit            refused;  // disabled, no address, or retries used up
  int unsigned   attempts;

  `uvm_object_utils(i3c_target_req)

  function new(string name = "i3c_target_req");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    i3c_target_req r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) return;
    kind = r.kind;
    payload = r.payload;
    passive_only = r.passive_only;
    acked = r.acked;
    refused = r.refused;
    attempts = r.attempts;
  endfunction

  virtual function string convert2string();
    return $sformatf(
        "%s payload=[%s] acked=%0b refused=%0b attempts=%0d",
        kind.name(),
        i3c_q2s(
            payload
        ),
        acked,
        refused,
        attempts
    );
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_bus_seg : one segment decoded from the bus
//------------------------------------------------------------------------------
class i3c_bus_seg extends uvm_sequence_item;
  i3c_seg_kind_e kind;
  bit after_start;  // START, not Sr
  bit [6:0] addr;
  i3c_dir_e dir;
  bit ack;
  i3c_byte_q data;  // payload; for a CCC without code and def byte
  bit tbits[$];  // ninth bits
  bit [7:0] ccc;  // valid for I3C_SEG_CCC and I3C_SEG_CCC_DIRECT
  bit has_def;
  bit [7:0] def_byte;
  bit parity_error;
  bit aborted;  // frame ended inside a byte
  bit read_aborted;  // controller ended the read during T = 1
  bit target_ended;  // read ended with T = 0
  bit ended_by_stop;
  // ENTDAA round
  bit [47:0] pid;
  bit [7:0] bcr;
  bit [7:0] dcr;
  bit [6:0] da;
  bit da_ack;
  i3c_device_cfg dev;  // device, when the address is known
  i3c_device_cfg reset_devs[$];  // target reset: devices reset as a whole
  realtime t_start;
  realtime t_end;
  realtime min_period;  // shortest SCL period in the segment

  `uvm_object_utils(i3c_bus_seg)

  function new(string name = "i3c_bus_seg");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    i3c_bus_seg r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) return;
    kind = r.kind;
    after_start = r.after_start;
    addr = r.addr;
    dir = r.dir;
    ack = r.ack;
    data = r.data;
    tbits = r.tbits;
    ccc = r.ccc;
    has_def = r.has_def;
    def_byte = r.def_byte;
    parity_error = r.parity_error;
    aborted = r.aborted;
    read_aborted = r.read_aborted;
    target_ended = r.target_ended;
    ended_by_stop = r.ended_by_stop;
    pid = r.pid;
    bcr = r.bcr;
    dcr = r.dcr;
    da = r.da;
    da_ack = r.da_ack;
    dev = r.dev;
    reset_devs = r.reset_devs;
    t_start = r.t_start;
    t_end = r.t_end;
    min_period = r.min_period;
  endfunction

  virtual function string convert2string();
    string s = $sformatf(
        "%s %s%02h/%s %s",
        kind.name(),
        after_start ? "S " : "Sr ",
        addr,
        dir == I3C_READ ? "R" : "W",
        ack ? "ACK" : "NACK"
    );
    if (kind == I3C_SEG_CCC || kind == I3C_SEG_CCC_DIRECT)
      s = {s, $sformatf(" ccc=%02h", ccc), has_def ? $sformatf("/%02h", def_byte) : ""};
    if (kind == I3C_SEG_DAA)
      s = {
        s,
        $sformatf(
            " pid=%012h bcr=%02h dcr=%02h da=%02h %s", pid, bcr, dcr, da, da_ack ? "ACK" : "NACK"
        )
      };
    else s = {s, $sformatf(" [%s]", i3c_q2s(data))};
    if (parity_error) s = {s, " PARITY_ERROR"};
    if (aborted) s = {s, " ABORTED"};
    if (read_aborted) s = {s, " READ_ABORTED"};
    return {s, ended_by_stop ? " P" : " Sr"};
  endfunction
endclass
