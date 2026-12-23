//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_base_test.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Base test of the self-test: builds the environment, assigns
//                addresses and provides check functions.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// Turns announced UVM errors into infos and counts them
class i3c_error_catcher extends uvm_report_catcher;
  int unsigned want[string];
  int unsigned seen[string];
  function new(string name = "i3c_error_catcher");
    super.new(name);
  endfunction
  virtual function action_e catch();
    string id = get_id();
    if (get_severity() == UVM_ERROR && want.exists(id)) begin
      seen[id] = seen.exists(id) ? seen[id] + 1 : 1;
      set_severity(UVM_INFO);
    end
    return THROW;
  endfunction
endclass

// Sequence used as a handle for the convenience tasks
class i3c_direct_seq extends i3c_controller_base_seq;
  `uvm_object_utils(i3c_direct_seq)
  function new(string name = "i3c_direct_seq");
    super.new(name);
  endfunction
endclass

class i3c_base_test extends uvm_test;
  i3c_env                 env;
  i3c_env_cfg             cfg;
  i3c_direct_seq          c;  // controller access
  i3c_error_catcher       catcher;
  i3c_checker             chk;
  i3c_target_state        st                      [$];
  i3c_target_app          app                     [$];
  bit               [6:0] da                      [4];

  `uvm_component_utils(i3c_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Device 0: IBI with mandatory byte, static address
  // Device 1: IBI with mandatory byte, limited speed, no static address
  // Device 2: IBI without payload, static address
  // Device 3: legacy I2C only
  virtual function void build_phase(uvm_phase phase);
    virtual i3c_if v;
    super.build_phase(phase);
    cfg = i3c_env_cfg::type_id::create("cfg");
    if (!uvm_config_db#(virtual i3c_if)::get(this, "", "ctl_vif", cfg.ctl.vif))
      `uvm_fatal("TB", "ctl_vif")
    if (!uvm_config_db#(virtual i3c_if)::get(this, "", "mon_vif", cfg.mon_vif))
      `uvm_fatal("TB", "mon_vif")
    for (int i = 0; i < 4; i++) begin
      i3c_device_cfg d = i3c_device_cfg::type_id::create($sformatf("dev%0d", i));
      if (!uvm_config_db#(virtual i3c_if)::get(this, "", $sformatf("tgt_vif%0d", i), v))
        `uvm_fatal("TB", "tgt_vif")
      d.check_memory = 1;
      case (i)
        0: begin
          d.pid = 48'h04A5_0010_1000;
          d.bcr = 8'h06;
          d.dcr = 8'hC6;
          d.has_static_addr = 1;
          d.static_addr = 7'h50;
        end
        1: begin
          d.pid = 48'h04A5_0000_2001;
          d.bcr = 8'h07;
          d.dcr = 8'h44;
          d.maxwr = 8'h01;
          d.maxrd = 8'h41;
          d.maxrdturn = 24'h000005;
        end
        2: begin
          d.pid = 48'h04A5_0008_3002;
          d.bcr = 8'h02;
          d.dcr = 8'h63;
          d.has_static_addr = 1;
          d.static_addr = 7'h52;
          d.mrl = 16'd16;
        end
        default: begin
          d.is_i2c_only = 1;
          d.has_static_addr = 1;
          d.static_addr = 7'h29;
        end
      endcase
      void'(cfg.add_target(v, d));
    end
    configure();
    uvm_config_db#(i3c_env_cfg)::set(this, "env", "cfg", cfg);
    env = i3c_env::type_id::create("env", this);
  endfunction

  virtual function void configure();
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    chk     = env.chk;
    catcher = new();
    uvm_report_cb::add(null, catcher);
    c = i3c_direct_seq::type_id::create("c");
    c.set_sequencer(env.ctl.sqr);
    foreach (env.tgt[i]) begin
      st.push_back(env.tgt[i].drv.st);
      app.push_back(env.tgt[i].drv.app);
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    #100ns;
    body();
    #2us;
    phase.drop_objection(this);
  endtask

  virtual task body();
  endtask

  // Helpers -------------------------------------------------------------------
  // Declares that this test verifies a requirement
  function void covers(string id);
    `uvm_info("REQ", $sformatf("I3C-VIP-REQ-%s", id), UVM_LOW)
  endfunction

  function void expect_true(bit ok, string what);
    if (ok) `uvm_info("CHECK", {"ok: ", what}, UVM_HIGH)
    else `uvm_error("CHECK", what)
  endfunction

  function void expect_eq(longint unsigned got, longint unsigned want, string what);
    if (got == want) `uvm_info("CHECK", $sformatf("ok: %s = %0h", what, got), UVM_HIGH)
    else `uvm_error("CHECK", $sformatf("%s is %0h, expected %0h", what, got, want))
  endfunction

  function void expect_error(string id, int unsigned n);
    catcher.want[id] = n;
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    foreach (catcher.want[id]) begin
      int unsigned s = catcher.seen.exists(id) ? catcher.seen[id] : 0;
      if (s != catcher.want[id])
        `uvm_error("CHECK", $sformatf("%0d errors %s, expected %0d", s, id, catcher.want[id]))
    end
  endfunction

  function i3c_byte_q ramp(int unsigned n, bit [7:0] first = 0);
    i3c_byte_q q;
    for (int i = 0; i < int'(n); i++) q.push_back(first + 8'(i));
    return q;
  endfunction

  function i3c_byte_q b1(bit [7:0] a);
    i3c_byte_q q;
    q.push_back(a);
    return q;
  endfunction

  function i3c_byte_q b2(bit [7:0] a, bit [7:0] b);
    i3c_byte_q q;
    q.push_back(a);
    q.push_back(b);
    return q;
  endfunction

  function i3c_byte_q b3(bit [7:0] a, bit [7:0] b, bit [7:0] d);
    i3c_byte_q q;
    q.push_back(a);
    q.push_back(b);
    q.push_back(d);
    return q;
  endfunction

  // ENTDAA with fixed addresses. Arbitration order is device 1, 2, 0.
  task init_bus();
    c.ccc_broadcast(CCC_RSTDAA_B);
    void'(c.make(I3C_OP_ENTDAA));
    c.it.daa_addrs.push_back(7'h11);
    c.it.daa_addrs.push_back(7'h12);
    c.it.daa_addrs.push_back(7'h10);
    c.send();
    expect_eq(c.it.daa_found.size(), 3, "devices found by ENTDAA");
    da[0] = 7'h10;
    da[1] = 7'h11;
    da[2] = 7'h12;
    da[3] = 7'h29;
  endtask

  task ibi(int t, i3c_byte_q payload, output i3c_target_req r, input bit passive = 0);
    i3c_target_request_seq s = i3c_target_request_seq::type_id::create("s");
    s.payload = payload;
    s.passive_only = passive;
    s.start(env.tgt[t].sqr);
    r = s.req_item;
  endtask

  task hot_join(int t, output i3c_target_req r, input bit passive = 0);
    i3c_target_request_seq s = i3c_target_request_seq::type_id::create("s");
    s.kind = I3C_REQ_HOT_JOIN;
    s.passive_only = passive;
    s.start(env.tgt[t].sqr);
    r = s.req_item;
  endtask
endclass
