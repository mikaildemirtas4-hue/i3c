//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_checker.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Protocol and timing rules. Every rule has an identifier, a
//                severity, an enable and counters.
//                A test that provokes a violation announces it with
//                expect_violation(). An announced violation that does not
//                happen is an error, so a negative test cannot pass by
//                accident.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

typedef enum int {
  // Timing
  I3C_TIM_SCL_LOW,
  I3C_TIM_SCL_HIGH,
  I3C_TIM_SCL_PERIOD,
  I3C_TIM_OD_LOW,
  I3C_TIM_SETUP,
  I3C_TIM_CAS,
  I3C_TIM_CBP,
  I3C_TIM_CBSR,
  I3C_TIM_BUF,
  I3C_TIM_I2C_LOW,
  I3C_TIM_I2C_HIGH,
  I3C_TIM_I2C_SETUP,
  // Signal integrity
  I3C_BUS_CONTENTION,
  I3C_BUS_UNKNOWN,
  // Frame
  I3C_FRM_INCOMPLETE_BYTE,
  I3C_FRM_RESERVED_HEADER,
  I3C_FRM_BCAST_NACK,
  I3C_FRM_WR_PARITY,
  // CCC
  I3C_CCC_CODE_PARITY,
  I3C_CCC_DATA_PARITY,
  I3C_CCC_DIRECTION,
  I3C_CCC_LENGTH,
  I3C_CCC_UNKNOWN,
  // Address assignment
  I3C_DAA_PARITY,
  I3C_DAA_HEADER,
  I3C_DAA_DUPLICATE,
  I3C_DAA_RESERVED,
  I3C_DAA_NACK,
  // Target requests
  I3C_IBI_DISABLED,
  I3C_IBI_NO_MDB,
  I3C_IBI_NOT_CAPABLE,
  I3C_IBI_TOO_LONG,
  I3C_HJ_DISABLED,
  // Length limits
  I3C_LEN_MWL,
  I3C_LEN_MRL,
  I3C_RULE_LAST
} i3c_rule_e;

class i3c_checker extends uvm_subscriber #(i3c_bus_seg);
  i3c_limits            limits;
  i3c_bus_table         bus_table;  // owned by the monitor
  virtual i3c_if        vif;

  bit                   enabled                            [ I3C_RULE_LAST];
  uvm_severity          severity                           [ I3C_RULE_LAST];
  int unsigned          checked                            [ I3C_RULE_LAST];
  int unsigned          failed                             [ I3C_RULE_LAST];
  int unsigned          expected                           [ I3C_RULE_LAST];
  bit                   any_number                         [ I3C_RULE_LAST];

  // Protocol state per device
  protected bit         ibi_off                            [i3c_device_cfg];
  protected bit         hj_off;
  protected bit  [15:0] mwl                                [i3c_device_cfg];
  protected bit  [15:0] mrl                                [i3c_device_cfg];
  protected bit  [ 7:0] ibi_max                            [i3c_device_cfg];

  `uvm_component_utils(i3c_checker)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    foreach (enabled[i]) begin
      enabled[i]  = 1;
      severity[i] = UVM_ERROR;
    end
    // Legal on the bus, but rarely intended
    severity[I3C_CCC_UNKNOWN] = UVM_WARNING;
    severity[I3C_LEN_MWL]     = UVM_WARNING;
  endfunction

  static function string rule_name(int r);
    i3c_rule_e e = i3c_rule_e'(r);
    return e.name();
  endfunction

  // Announces n violations of a rule; n = 0 accepts any number, at least one
  function void expect_violation(i3c_rule_e r, int unsigned n = 1);
    if (n == 0) any_number[r] = 1;
    else expected[r] += n;
  endfunction

  function void set_enable(i3c_rule_e r, bit on);
    enabled[r] = on;
  endfunction

  function void set_severity(i3c_rule_e r, uvm_severity s);
    severity[r] = s;
  endfunction

  function void check_rule(i3c_rule_e r, bit ok, string msg = "");
    if (!enabled[r]) return;
    checked[r]++;
    if (ok) return;
    failed[r]++;
    if (any_number[r] || failed[r] <= expected[r]) begin
      `uvm_info(rule_name(r), {"Expected violation: ", msg}, UVM_MEDIUM)
      return;
    end
    case (severity[r])
      UVM_INFO:    `uvm_info(rule_name(r), msg, UVM_LOW)
      UVM_WARNING: `uvm_warning(rule_name(r), msg)
      UVM_FATAL:   `uvm_fatal(rule_name(r), msg)
      default:     `uvm_error(rule_name(r), msg)
    endcase
  endfunction

  virtual task run_phase(uvm_phase phase);
    if (vif == null) return;
    forever begin
      @(posedge vif.contention_i);
      // When SDA changes hands after the falling SCL edge, the old driver holds
      // its bit while a fast new one already drives. That is only an error if it
      // lasts too long or reaches the SCL high phase.
      if (vif.scl_i === 1'b0) begin
        fork
          begin
            fork
              #(limits.handoff);
              wait (vif.contention_i !== 1'b1);
              wait (vif.scl_i !== 1'b0);
            join_any
            disable fork;
          end
        join
      end
      if (vif.contention_i === 1'b1)
        check_rule(I3C_BUS_CONTENTION, 0, "Two devices drive opposite levels");
    end
  endtask

  // Called by the monitor for every bit ---------------------------------------
  function void bit_timing(i3c_bit_sampler s, i3c_phase_e ph, bit has_high);
    realtime e = limits.eps;
    check_rule(I3C_BUS_UNKNOWN, !$isunknown(vif.sda_i) && !$isunknown(vif.scl_i),
               "X or Z on the bus");
    if (ph == I3C_PH_I2C) begin
      check_rule(I3C_TIM_I2C_LOW, s.t_low >= limits.i2c_low - e, $sformatf(
                 "I2C SCL low %0.2f ns", s.t_low));
      check_rule(I3C_TIM_I2C_SETUP, s.t_setup >= limits.i2c_su_dat - e, $sformatf(
                 "I2C SDA setup %0.2f ns", s.t_setup));
      if (has_high)
        check_rule(I3C_TIM_I2C_HIGH, s.t_high >= limits.i2c_high - e, $sformatf(
                   "I2C SCL high %0.2f ns", s.t_high));
      return;
    end
    check_rule(I3C_TIM_SCL_LOW, s.t_low >= limits.scl_low - e, $sformatf("SCL low %0.2f ns", s.t_low
               ));
    check_rule(I3C_TIM_SETUP, s.t_setup >= limits.su_pp - e, $sformatf(
               "SDA setup %0.2f ns", s.t_setup));
    if (ph == I3C_PH_OD)
      check_rule(I3C_TIM_OD_LOW, s.t_low >= limits.od_low - e, $sformatf(
                 "Open-drain SCL low %0.2f ns", s.t_low));
    if (has_high) begin
      check_rule(I3C_TIM_SCL_HIGH, s.t_high >= limits.scl_high - e, $sformatf(
                 "SCL high %0.2f ns", s.t_high));
      check_rule(I3C_TIM_SCL_PERIOD, s.t_low + s.t_high >= limits.scl_period - e, $sformatf(
                 "SCL period %0.2f ns", s.t_low + s.t_high));
    end
  endfunction

  // Decoded segments ----------------------------------------------------------
  virtual function void write(i3c_bus_seg t);
    bit payload_ok = !t.parity_error && !t.aborted;
    foreach (t.reset_devs[i]) device_was_reset(t.reset_devs[i]);
    if (t.kind inside {I3C_SEG_HDR_EXIT, I3C_SEG_TARGET_RESET}) return;
    check_rule(I3C_FRM_INCOMPLETE_BYTE, !t.aborted, {
               "START or STOP inside a byte: ", t.convert2string()});
    if (t.kind != I3C_SEG_DAA)
      check_rule(I3C_FRM_RESERVED_HEADER, !i3c_is_te0_header(t.addr, t.dir), $sformatf(
                 "Header %02h/%0d is a corrupted broadcast header", t.addr, t.dir));
    case (t.kind)
      I3C_SEG_BCAST: check_rule(I3C_FRM_BCAST_NACK, t.ack, "No device acknowledges 7'h7E/W");
      I3C_SEG_CCC: begin
        int lo, hi;
        check_rule(I3C_FRM_BCAST_NACK, t.ack, "No device acknowledges 7'h7E/W");
        if (!i3c_ccc_is_direct(t.ccc)) begin
          check_rule(I3C_CCC_DATA_PARITY, !t.parity_error || t.data.size() == 0,
                     "Broadcast CCC data parity");
          if (payload_ok && i3c_ccc_length(t.ccc, lo, hi))
            check_rule(I3C_CCC_LENGTH, t.data.size() >= lo && t.data.size() <= hi, $sformatf(
                       "CCC %02h with %0d data bytes", t.ccc, t.data.size()));
        end
        check_rule(I3C_CCC_CODE_PARITY, !(t.parity_error && t.data.size() == 0), "CCC code parity");
        if (payload_ok) begin
          i3c_ccc_e c;
          check_rule(I3C_CCC_UNKNOWN, $cast(c, t.ccc), $sformatf(
                     "CCC %02h is not a standard code", t.ccc));
          if (!i3c_ccc_is_direct(t.ccc)) track_all(t.ccc, t.data);
        end
      end
      I3C_SEG_CCC_DIRECT: begin
        int lo, hi, want;
        want = i3c_ccc_direction(t.ccc);
        if (want < 2)
          check_rule(I3C_CCC_DIRECTION, int'(t.dir) == want, $sformatf(
                     "CCC %02h with wrong R/W bit", t.ccc));
        check_rule(I3C_CCC_DATA_PARITY, !t.parity_error, "Direct CCC data parity");
        if (t.ack && payload_ok && int'(t.dir) == want && !t.read_aborted && i3c_ccc_length(
                t.ccc, lo, hi
            ))
          check_rule(I3C_CCC_LENGTH, t.data.size() >= lo && t.data.size() <= hi, $sformatf(
                     "CCC %02h with %0d data bytes", t.ccc, t.data.size()));
        if (t.ack && payload_ok && t.dev != null) track_one(t.ccc, t.dev, t.data);
      end
      I3C_SEG_DAA: begin
        check_rule(I3C_DAA_HEADER, {t.addr, t.dir} == {I3C_BCAST_ADDR, 1'b1},
                   "ENTDAA round without 7'h7E/R");
        if (t.ack && !t.aborted && {t.addr, t.dir} == {I3C_BCAST_ADDR, 1'b1}) begin
          check_rule(I3C_DAA_PARITY, !t.parity_error, "Parity of the assigned address");
          check_rule(I3C_DAA_RESERVED, !i3c_addr_is_reserved(t.da), $sformatf(
                     "Reserved address %02h assigned", t.da));
          check_rule(I3C_DAA_NACK, t.da_ack || t.parity_error, "Assigned address not acknowledged");
        end
      end
      I3C_SEG_PRIVATE: begin
        check_rule(I3C_FRM_WR_PARITY, !t.parity_error, "Write data parity");
        // A limit of 0 means that the device has none
        if (t.dev != null && t.ack) begin
          if (t.dir == I3C_WRITE && get_mwl(t.dev) != 0)
            check_rule(I3C_LEN_MWL, t.data.size() <= get_mwl(t.dev), $sformatf(
                       "%0d bytes written, limit %0d", t.data.size(), get_mwl(t.dev)));
          if (t.dir == I3C_READ && get_mrl(t.dev) != 0)
            check_rule(I3C_LEN_MRL, t.data.size() <= get_mrl(t.dev), $sformatf(
                       "%0d bytes read, limit %0d", t.data.size(), get_mrl(t.dev)));
        end
      end
      I3C_SEG_IBI:
      if (t.dev != null) begin
        check_rule(I3C_IBI_DISABLED, !ibi_off.exists(t.dev), $sformatf(
                   "IBI from %02h after DISEC", t.addr));
        check_rule(I3C_IBI_NOT_CAPABLE, t.dev.ibi_capable(), $sformatf(
                   "IBI from %02h, BCR[1] is 0", t.addr));
        if (t.ack && t.dev.ibi_has_mdb()) begin
          check_rule(I3C_IBI_NO_MDB, t.data.size() > 0, "Mandatory data byte missing");
          if (get_ibi_max(t.dev) != 0)
            check_rule(I3C_IBI_TOO_LONG, t.data.size() <= get_ibi_max(t.dev), $sformatf(
                       "%0d payload bytes, limit %0d", t.data.size(), get_ibi_max(t.dev)));
        end
      end
      I3C_SEG_HOT_JOIN: check_rule(I3C_HJ_DISABLED, !hj_off, "Hot-join after DISEC");
      default: ;
    endcase
  endfunction

  protected function int unsigned get_mwl(i3c_device_cfg d);
    return mwl.exists(d) ? mwl[d] : d.mwl;
  endfunction
  protected function int unsigned get_mrl(i3c_device_cfg d);
    return mrl.exists(d) ? mrl[d] : d.mrl;
  endfunction
  protected function int unsigned get_ibi_max(i3c_device_cfg d);
    return ibi_max.exists(d) ? ibi_max[d] : d.ibi_max;
  endfunction

  protected function void track_one(bit [7:0] code, i3c_device_cfg d, i3c_byte_q q);
    if (q.size() == 0) return;
    case (code & 8'h7F)
      CCC_ENEC_B: if (q[0][I3C_EVB_INT]) ibi_off.delete(d);
      CCC_DISEC_B: if (q[0][I3C_EVB_INT]) ibi_off[d] = 1;
      CCC_SETMWL_B: if (q.size() >= 2) mwl[d] = {q[0], q[1]};
      CCC_SETMRL_B:
      if (q.size() >= 2) begin
        mrl[d] = {q[0], q[1]};
        if (q.size() >= 3) ibi_max[d] = q[2];
      end
      default: ;
    endcase
  endfunction

  protected function void track_all(bit [7:0] code, i3c_byte_q q);
    foreach (bus_table.by_pid[p]) track_one(code, bus_table.by_pid[p], q);
    if (q.size() == 0) return;
    if (code == CCC_ENEC_B && q[0][I3C_EVB_HJ]) hj_off = 0;
    if (code == CCC_DISEC_B && q[0][I3C_EVB_HJ]) hj_off = 1;
  endfunction

  // A device returned to its power-up state (reset pin or target reset)
  function void device_was_reset(i3c_device_cfg d);
    ibi_off.delete(d);
    mwl.delete(d);
    mrl.delete(d);
    ibi_max.delete(d);
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    for (int i = 0; i < I3C_RULE_LAST; i++) begin
      if (failed[i] < expected[i] || (any_number[i] && failed[i] == 0))
        `uvm_error("I3C_EXPECTED", $sformatf(
                   "%s: %0d violations expected, %0d seen",
                   rule_name(
                       i
                   ),
                   any_number[i] ? 1 : expected[i],
                   failed[i]
                   ))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    string s = "\n rule                         checked   failed expected\n";
    super.report_phase(phase);
    for (int i = 0; i < I3C_RULE_LAST; i++)
    s = {s, $sformatf(" %-26s %9d %8d %8d\n", rule_name(i), checked[i], failed[i], expected[i])};
    `uvm_info("I3C_RULES", s, UVM_LOW)
  endfunction
endclass
