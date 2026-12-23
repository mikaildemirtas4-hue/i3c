//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_config.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Configuration objects: identity of a device, table of known
//                devices and addresses, agent configuration and environment
//                configuration.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// Identity and capabilities of one device. Configures a target agent and tells
// the controller, monitor and scoreboard about a design under test.
class i3c_device_cfg extends uvm_object;
  bit [6:0] static_addr;
  bit has_static_addr = 0;
  bit is_i2c_only = 0;  // legacy I2C device, ignores I3C traffic
  bit [47:0] pid = 48'h0;
  bit [7:0] bcr = 8'h00;
  bit [7:0] dcr = 8'h00;
  bit [15:0] mwl = 16'd256;
  bit [15:0] mrl = 16'd256;
  bit [7:0] ibi_max = 8'd0;  // 0: no limit
  bit [7:0] maxwr = 8'h00;  // GETMXDS
  bit [7:0] maxrd = 8'h00;
  bit [23:0] maxrdturn = 24'h0;
  bit periph_reset_drops_da = 0;  // address lost at a peripheral reset
  bit [7:0] rst_time_periph = 8'h01;  // RSTACT read, defining byte 8'h81
  bit [7:0] rst_time_chip = 8'h01;  // RSTACT read, defining byte 8'h82
  i3c_byte_q caps;  // GETCAPS bytes, first byte first
  // Expected behavior, for the scoreboard
  bit check_identity = 1;  // compare PID, BCR, DCR, MWL, MRL reads
  bit check_memory = 0;  // compare register reads with writes
  int unsigned reg_addr_bytes = 1;  // register offset size used by check_memory

  `uvm_object_utils(i3c_device_cfg)

  function new(string name = "i3c_device_cfg");
    super.new(name);
    caps.push_back(8'h00);  // no HDR mode
    caps.push_back(8'h01);  // I3C v1.1
    caps.push_back(8'h00);
  endfunction

  function bit ibi_capable();
    return bcr[1];
  endfunction
  function bit ibi_has_mdb();
    return bcr[2];
  endfunction
  function bit speed_limited();
    return bcr[0];
  endfunction

  virtual function string convert2string();
    return $sformatf(
        "pid=%012h bcr=%02h dcr=%02h sa=%s",
        pid,
        bcr,
        dcr,
        has_static_addr ? $sformatf(
            "%02h", static_addr
        ) : "none"
    );
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_bus_table : addresses known on the bus. The controller fills its own copy
// from address assignment; the monitor keeps another one by snooping.
//------------------------------------------------------------------------------
class i3c_bus_table extends uvm_object;
  i3c_device_cfg by_da[bit  [ 6:0]];  // dynamic address -> device
  i3c_device_cfg by_pid[bit [47:0]];  // devices known in advance
  i3c_device_cfg by_sa[bit  [ 6:0]];  // static address -> device

  `uvm_object_utils(i3c_bus_table)

  function new(string name = "i3c_bus_table");
    super.new(name);
  endfunction

  // Announces a device before it has a dynamic address
  function void add_known(i3c_device_cfg d);
    if (!d.is_i2c_only) by_pid[d.pid] = d;
    if (d.has_static_addr) by_sa[d.static_addr] = d;
  endfunction

  function void assign_da(bit [6:0] da, i3c_device_cfg d);
    bit [6:0] old[$];
    foreach (by_da[a]) if (by_da[a] == d) old.push_back(a);
    foreach (old[i]) by_da.delete(old[i]);
    by_da[da] = d;
  endfunction

  function void assign_from_daa(bit [47:0] pid, bit [7:0] bcr, bit [7:0] dcr, bit [6:0] da);
    i3c_device_cfg d;
    if (by_pid.exists(pid)) d = by_pid[pid];
    else begin
      d = new("discovered");
      d.pid = pid;
      d.bcr = bcr;
      d.dcr = dcr;
      d.check_identity = 0;
      by_pid[pid] = d;
    end
    assign_da(da, d);
  endfunction

  function void assign_from_sa(bit [6:0] sa, bit [6:0] da);
    i3c_device_cfg d;
    if (by_sa.exists(sa)) d = by_sa[sa];
    else begin
      d = new("discovered");
      d.has_static_addr = 1;
      d.static_addr = sa;
      d.check_identity = 0;
      by_sa[sa] = d;
    end
    assign_da(da, d);
  endfunction

  function void readdress(bit [6:0] from_da, bit [6:0] to_da);
    i3c_device_cfg d;
    if (!by_da.exists(from_da)) return;
    d = by_da[from_da];
    by_da.delete(from_da);
    by_da[to_da] = d;
  endfunction

  function void assign_all_static();
    foreach (by_sa[a]) begin
      if (!by_sa[a].is_i2c_only && !has_da(by_sa[a])) by_da[a] = by_sa[a];
    end
  endfunction

  function bit has_da(i3c_device_cfg d);
    foreach (by_da[a]) if (by_da[a] == d) return 1;
    return 0;
  endfunction

  function bit find_da(bit [47:0] pid, output bit [6:0] da);
    foreach (by_da[a])
    if (by_da[a].pid == pid) begin
      da = a;
      return 1;
    end
    return 0;
  endfunction

  function void reset_da();
    by_da.delete();
  endfunction

  function void forget_da(i3c_device_cfg d);
    bit [6:0] a[$];
    foreach (by_da[k]) if (by_da[k] == d) a.push_back(k);
    foreach (a[i]) by_da.delete(a[i]);
  endfunction

  // Target reset bookkeeping. RSTACT is valid until the next START. A reset
  // pattern without RSTACT resets the peripheral, and the whole target if the
  // previous one was also a default one with no RSTACT or GETSTATUS since.
  protected bit [7:0] action  [i3c_device_cfg];
  protected bit       escalate[i3c_device_cfg];

  function void note_start();
    action.delete();
  endfunction

  // d = null: every device
  function void note_rstact(i3c_device_cfg d, bit [7:0] a);
    if (d != null) begin
      action[d] = a;
      escalate.delete(d);
    end else begin
      foreach (by_pid[p]) action[by_pid[p]] = a;
      escalate.delete();
    end
  endfunction

  function void note_getstatus(i3c_device_cfg d);
    if (d != null) escalate.delete(d);
  endfunction

  // Applies a reset pattern. Returns the devices that lost all their state.
  function void reset_pattern(output i3c_device_cfg whole[$]);
    whole.delete();
    foreach (by_pid[p]) begin
      i3c_device_cfg d = by_pid[p];
      bit            chosen = action.exists(d);
      if (chosen && action[d] == 8'h00) continue;
      if ((chosen && action[d] == 8'h02) || (!chosen && escalate.exists(d))) begin
        whole.push_back(d);
        forget_da(d);
        escalate.delete(d);
      end else begin
        if (d.periph_reset_drops_da) forget_da(d);
        if (!chosen) escalate[d] = 1;
      end
    end
    action.delete();
  endfunction

  function void device_was_reset(i3c_device_cfg d);
    forget_da(d);
    escalate.delete(d);
  endfunction

  function i3c_device_cfg get_da(bit [6:0] da);
    return by_da.exists(da) ? by_da[da] : null;
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_agent_cfg : one agent
//------------------------------------------------------------------------------
typedef enum bit [1:0] {
  I3C_CONTROLLER,
  I3C_TARGET,
  I3C_MONITOR_ONLY
} i3c_role_e;

class i3c_agent_cfg extends uvm_object;
  virtual i3c_if vif;
  i3c_role_e role = I3C_MONITOR_ONLY;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  i3c_timing timing;

  // Controller role ----------------------------------------------------------
  i3c_bus_table table_h;  // filled by the controller driver
  bit ibi_accept = 1;  // ACK in-band interrupts
  bit hj_accept = 1;  // ACK hot-join
  int unsigned ibi_max_bytes = 256;
  int unsigned daa_max_rounds = 64;
  bit i2c_scl_open_drain = 1;  // allows clock stretching
  bit [6:0] da_pool_next = 7'h08;

  // Target role --------------------------------------------------------------
  i3c_device_cfg dev;
  int unsigned nack_percent = 0;  // random address NACK
  bit hj_enabled_at_reset = 1;
  bit ibi_enabled_at_reset = 1;
  int unsigned req_retry_max = 16;  // IBI/HJ attempts before giving up
  int unsigned i2c_stretch_percent = 0;
  realtime i2c_stretch_time = 2us;

  // Fault injection in the target (all off by default)
  bit err_corrupt_read = 0;  // flips bit 0 of read byte 0
  bit err_ack_foreign_addr = 0;  // answers foreign_addr too
  bit [6:0] foreign_addr = 7'h00;
  bit err_ibi_without_mdb = 0;
  bit err_nack_da = 0;  // refuses its new address

  `uvm_object_utils(i3c_agent_cfg)

  function new(string name = "i3c_agent_cfg");
    super.new(name);
    timing  = new("timing");
    table_h = new("table_h");
    dev     = new("dev");
  endfunction

  // Next free, non-reserved dynamic address
  virtual function bit [6:0] alloc_da();
    bit [6:0] a = da_pool_next;
    repeat (128) begin
      if (!i3c_addr_is_reserved(a) && !table_h.by_da.exists(a) && !table_h.by_sa.exists(a)) begin
        da_pool_next = a + 7'd1;
        return a;
      end
      a = a + 7'd1;
    end
    `uvm_error("I3C_CFG", "No free dynamic address left")
    return 7'h08;
  endfunction
endclass

//------------------------------------------------------------------------------
// i3c_env_cfg : whole environment
//------------------------------------------------------------------------------
class i3c_env_cfg extends uvm_object;
  bit            has_controller                                                             = 1;
  bit            has_scoreboard                                                             = 1;
  bit            has_coverage                                                               = 1;
  bit            has_checker                                                                = 1;
  i3c_agent_cfg  ctl;  // controller agent
  i3c_agent_cfg  tgt                             [$];  // target agents
  virtual i3c_if mon_vif;  // passive bus monitor
  i3c_device_cfg known                           [$];  // devices on the bus, DUTs included
  i3c_limits     limits;
  // On the wire an IBI cannot be told from a private read that follows START
  // directly. By default such a header is an IBI; set to 0 if the controller
  // under test starts private reads without 7'h7E.
  bit            start_da_read_is_ibi                                                       = 1;

  `uvm_object_utils(i3c_env_cfg)

  function new(string name = "i3c_env_cfg");
    super.new(name);
    ctl      = new("ctl");
    ctl.role = I3C_CONTROLLER;
    limits   = new("limits");
  endfunction

  // Adds a VIP target. The device is also announced to monitor and scoreboard.
  function i3c_agent_cfg add_target(virtual i3c_if vif, i3c_device_cfg dev);
    i3c_agent_cfg a = new($sformatf("tgt%0d", tgt.size()));
    a.role = I3C_TARGET;
    a.vif  = vif;
    a.dev  = dev;
    tgt.push_back(a);
    known.push_back(dev);
    return a;
  endfunction

  // Announces a device that is not a VIP model, normally the DUT
  function void add_dut(i3c_device_cfg dev);
    known.push_back(dev);
  endfunction
endclass
