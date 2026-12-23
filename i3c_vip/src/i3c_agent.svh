//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_agent.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Controller and target agents, virtual sequencer and
//                environment.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

typedef uvm_sequencer#(i3c_item) i3c_controller_sequencer;
typedef uvm_sequencer#(i3c_target_req) i3c_target_sequencer;

class i3c_controller_agent extends uvm_agent;
  i3c_agent_cfg            cfg;
  i3c_controller_driver    drv;
  i3c_controller_sequencer sqr;
  `uvm_component_utils(i3c_controller_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null && !uvm_config_db#(i3c_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("I3C_CFG", "No i3c_agent_cfg for this controller agent")
    is_active = cfg.is_active;
    if (is_active == UVM_ACTIVE) begin
      drv = i3c_controller_driver::type_id::create("drv", this);
      sqr = i3c_controller_sequencer::type_id::create("sqr", this);
      drv.cfg = cfg;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass

class i3c_target_agent extends uvm_agent;
  i3c_agent_cfg        cfg;
  i3c_target_driver    drv;
  i3c_target_sequencer sqr;
  `uvm_component_utils(i3c_target_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null && !uvm_config_db#(i3c_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("I3C_CFG", "No i3c_agent_cfg for this target agent")
    is_active = cfg.is_active;
    if (is_active == UVM_ACTIVE) begin
      drv = i3c_target_driver::type_id::create("drv", this);
      sqr = i3c_target_sequencer::type_id::create("sqr", this);
      drv.cfg = cfg;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass

class i3c_virtual_sequencer extends uvm_sequencer;
  i3c_env_cfg              cfg;
  i3c_controller_sequencer ctl;
  i3c_target_sequencer     tgt [$];
  `uvm_component_utils(i3c_virtual_sequencer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

class i3c_env extends uvm_env;
  i3c_env_cfg           cfg;
  i3c_controller_agent  ctl;
  i3c_target_agent      tgt  [$];
  i3c_monitor           mon;
  i3c_checker           chk;
  i3c_coverage          cov;
  i3c_scoreboard        sb;
  i3c_virtual_sequencer vsqr;
  `uvm_component_utils(i3c_env)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null && !uvm_config_db#(i3c_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("I3C_CFG", "No i3c_env_cfg for this environment")
    if (cfg.mon_vif == null) `uvm_fatal("I3C_CFG", "i3c_env_cfg.mon_vif is not set")
    if (cfg.has_controller) begin
      if (cfg.ctl.vif == null) `uvm_fatal("I3C_CFG", "i3c_env_cfg.ctl.vif is not set")
      ctl     = i3c_controller_agent::type_id::create("ctl", this);
      ctl.cfg = cfg.ctl;
    end
    foreach (cfg.tgt[i]) begin
      i3c_target_agent a = i3c_target_agent::type_id::create($sformatf("tgt%0d", i), this);
      a.cfg = cfg.tgt[i];
      tgt.push_back(a);
    end
    mon                      = i3c_monitor::type_id::create("mon", this);
    mon.vif                  = cfg.mon_vif;
    mon.limits               = cfg.limits;
    mon.start_da_read_is_ibi = cfg.start_da_read_is_ibi;
    if (cfg.has_checker) begin
      chk        = i3c_checker::type_id::create("chk", this);
      chk.vif    = cfg.mon_vif;
      chk.limits = cfg.limits;
      mon.chk    = chk;
    end
    if (cfg.has_coverage) cov = i3c_coverage::type_id::create("cov", this);
    if (cfg.has_scoreboard) begin
      sb     = i3c_scoreboard::type_id::create("sb", this);
      sb.cfg = cfg;
    end
    vsqr     = i3c_virtual_sequencer::type_id::create("vsqr", this);
    vsqr.cfg = cfg;
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    foreach (cfg.known[i]) begin
      if (!cfg.known[i].is_i2c_only && mon.bus_table.by_pid.exists(cfg.known[i].pid))
        `uvm_warning("I3C_CFG", $sformatf(
                     "PID %012h is used twice; devices are told apart by PID", cfg.known[i].pid))
      mon.bus_table.add_known(cfg.known[i]);
      cfg.ctl.table_h.add_known(cfg.known[i]);
    end
    if (chk != null) begin
      chk.bus_table = mon.bus_table;
      mon.ap.connect(chk.analysis_export);
    end
    if (cov != null) mon.ap.connect(cov.analysis_export);
    if (sb != null) begin
      mon.ap.connect(sb.bus_imp);
      mon.frame_ap.connect(sb.frame_imp);
      if (ctl != null && ctl.drv != null) ctl.drv.ap.connect(sb.ctl_imp);
      foreach (tgt[i]) if (tgt[i].drv != null) tgt[i].drv.ap.connect(sb.tgt_imp);
    end
    if (ctl != null) vsqr.ctl = ctl.sqr;
    foreach (tgt[i]) vsqr.tgt.push_back(tgt[i].sqr);
  endfunction

  // Call after a device was reset by its reset pin or lost power, which cannot
  // be seen on the bus. Resets by the target reset pattern are tracked already.
  virtual function void device_was_reset(i3c_device_cfg d);
    mon.bus_table.device_was_reset(d);
    cfg.ctl.table_h.device_was_reset(d);
    if (chk != null) chk.device_was_reset(d);
    if (sb != null) sb.device_was_reset(d);
  endfunction
endclass
