//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : nxp_interop_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Bench: VIP controller, one VIP target, the monitor and the
//                NXP I3C slave (separate download, see fetch_nxp.sh) on one
//                bus.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

interface nxp_app_if;  // system side of the NXP target
  timeunit 1ns; timeprecision 1ps;
  logic       rst_n = 1'b1;
  logic       ibi_req = 1'b0;
  logic       hj_req = 1'b0;
  logic [7:0] ibi_byte = 8'h00;
  logic       done;  // request acknowledged by the controller
  logic       nacked;
  logic [7:0] dyn_addr;  // [0] = valid
  logic [3:0] events;  // [0] IBI, [3] hot-join enabled
  logic       reg_err;
endinterface

module nxp_interop_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import nxp_interop_pkg::*;

  localparam int N = 3;  // controller, VIP target, NXP target
  localparam int MAX_REG = 62;
  realtime pad_delay = 4ns;  // the RTL is zero delay; tSCO is not

  i3c_if ctl_if ();
  i3c_if tgt_if ();
  i3c_if mon_if ();
  nxp_app_if app ();

  logic [N-1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;

  i3c_bus #(
      .N(N),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  assign scl_o[0] = ctl_if.scl_o;
  assign scl_oe[0] = ctl_if.scl_oe;
  assign sda_o[0] = ctl_if.sda_o;
  assign sda_oe[0] = ctl_if.sda_oe;
  assign scl_o[1] = tgt_if.scl_o;
  assign scl_oe[1] = tgt_if.scl_oe;
  assign sda_o[1] = tgt_if.sda_o;
  assign sda_oe[1] = tgt_if.sda_oe;
  assign scl_o[2] = 1'b0;
  assign scl_oe[2] = 1'b0;

  assign ctl_if.scl_i = scl;
  assign ctl_if.sda_i = sda;
  assign ctl_if.contention_i = contention;
  assign ctl_if.rst_n = 1'b1;
  assign tgt_if.scl_i = scl;
  assign tgt_if.sda_i = sda;
  assign tgt_if.contention_i = contention;
  assign tgt_if.rst_n = 1'b1;
  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  // 48 MHz system clock: 48 counts are the 1 us bus available time
  logic clk = 1'b0;
  always #10.416ns clk = ~clk;

  wire dut_o, dut_oe;
  logic dut_o_q = 1'b1, dut_oe_q = 1'b0;
  always @(dut_o) dut_o_q <= #(pad_delay) dut_o;
  always @(dut_oe) dut_oe_q <= #(pad_delay) dut_oe;
  assign sda_o[2]  = dut_o_q;
  assign sda_oe[2] = dut_oe_q;

  // 63 registers, because with 64 the end-of-range index wraps to 0. Written
  // and read back by the controller.
  i3c_auton_wrap_full #(
      .REG_RULES       (16'd0),
      .MAX_REG         (8'(MAX_REG)),
      .REG_WRITABLE    ({(MAX_REG + 1) {1'b1}}),
      .REG_READABLE    ({(MAX_REG + 1) {1'b0}}),
      .REG_RUN         ({(MAX_REG + 1) {1'b1}}),
      .REG_MASK        ({((MAX_REG + 1) * 8) {1'b1}}),
      .REG_BLEND       ({(MAX_REG + 1) {1'b0}}),
      .REG_REMAP       ({((MAX_REG + 1) * 8) {1'b1}}),
      .REG_RESET       ({((MAX_REG + 1) * 8) {1'b0}}),
      .ENA_ID48B       (3'd1),
      .ID_48B          (NXP_PID),
      .ID_DCR          (NXP_DCR),
      .ENA_SADDR       (2'd1),
      .SADDR_P         (NXP_SA),
      .ENA_IBI_MR_HJ   (4'b1011),                       // IBI, IBI data byte, hot-join
      .CLK_SLOW_BITS   (6),
      .CLK_SLOW_MATCH  (6'd47),
      .CLK_SLOW_HJMUL  (10'd1000),
      .ENA_CCC_HANDLING(6'b110011),                     // basic, maximum lengths, SETAASA, v1.1
      .ENA_TIMEC       (6'd0),                          // not in the free RTL
      .RSTACT_CONFIG   (26'd1)
  ) dut (
      .RSTn(app.rst_n),
      .CLK(clk),
      .CLK_SLOW(clk),
      .slow_gate(),
      .CLK_SLOW_TC(clk),
      .tc_slow_gate(),
      .pin_SCL_in(scl),
      .pin_SDA_in(sda),
      .pin_SDA_out(dut_o),
      .pin_SDA_oena(dut_oe),
      .pin_SDA_oena_rise(),
      .i2c_spike_ok(),
      .osync_started(),
      .o_read(),
      .osync_done(),
      .osync_any_touch(),
      .oraw_reg_touch(),
      .iraw_touch_OK('0),
      .wo_regs(),
      .ro_regs('0),
      .i_ibi_event(1'b0),
      .i_ibi_req(app.ibi_req),
      .i_hj_req(app.hj_req),
      .o_ibi_done(app.done),
      .o_ibi_nacked(app.nacked),
      .i_ibi_byte(app.ibi_byte),
      .cf_SlvEna(1'b1),
      .cf_SlvSA(8'd0),
      .cf_IdInst(4'd0),
      .cf_IdRand(1'b0),
      .cf_Partno(32'd0),
      .cf_IdBcr(8'd0),
      .cf_IdDcr(8'd0),
      .cf_IdVid(15'd0),
      .cf_SlvNack(1'b0),
      .cf_BAMatch(8'd0),
      .raw_ActState(),
      .raw_EvState(app.events),
      .raw_Request(),
      .raw_DynAddr(app.dyn_addr),
      .raw_timec_sync(),
      .raw_slvr_reset(),
      .iraw_rst_slvr_reset(1'b0),
      .sraw_ActMode(2'd0),
      .sraw_PendInt(4'd0),
      .sraw_StatusRes(8'd0),
      .raw_tb_reg_err(),
      .raw_fb_reg_err(app.reg_err),
      .mr_clk_SCL(),
      .mr_clk_SCL_n(),
      .mr_idx(),
      .mr_next_idx(),
      .mr_dir(),
      .mr_trans_w_done(),
      .mr_trans_r_done(),
      .mr_trans_ddrcmd(),
      .mr_trans_ccc_done(),
      .mr_wdata(),
      .mr_rdata(8'd0),
      .mr_rdata_none(1'b1),
      .mr_rdata_end(1'b1),
      .mr_bus_new(),
      .mr_bus_done(),
      .scan_single_clock(1'b0),
      .scan_clk(1'b0),
      .scan_no_rst(1'b0),
      .scan_no_gates(1'b0)
  );

  // +TRACE prints every pin change, with who drives SDA. +PAD_DELAY_PS=n changes tSCO.
  bit trace;
  initial begin
    int ps;
    trace = $test$plusargs("TRACE") != 0;
    if ($value$plusargs("PAD_DELAY_PS=%d", ps)) pad_delay = ps * 1ps;
  end
  always @(scl, sda, contention, sda_oe, sda_o)
    if (trace)
      $display(
          "PIN %0t scl=%b sda=%b oe=%b o=%b clash=%b",
          $realtime,
          scl,
          sda,
          sda_oe,
          sda_o,
          contention
      );

  initial begin
    #1ns app.rst_n = 1'b0;  // a real edge: the RTL resets asynchronously
    #50ns app.rst_n = 1'b1;
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "tgt_vif", tgt_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    uvm_config_db#(virtual nxp_app_if)::set(null, "*", "app_vif", app);
    run_test();
  end
endmodule
