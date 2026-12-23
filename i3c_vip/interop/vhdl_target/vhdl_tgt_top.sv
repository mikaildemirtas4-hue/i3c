//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : vhdl_tgt_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Bench: VIP controller, two VIP targets and the VHDL target
//                on one bus.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module vhdl_tgt_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import vhdl_tgt_test_pkg::*;

  localparam int N = 4;  // controller, two VIP targets, DUT

  i3c_if ctl_if ();
  i3c_if tgt_if[2] ();
  i3c_if mon_if ();
  vhdl_tgt_app_if app_if ();

  logic [N-1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;
  logic clk = 1'b0;
  always #2.5ns clk = ~clk;  // 200 MHz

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
  assign ctl_if.scl_i = scl;
  assign ctl_if.sda_i = sda;
  assign ctl_if.contention_i = contention;
  assign ctl_if.rst_n = 1'b1;
  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  for (genvar g = 0; g < 2; g++) begin : g_tgt
    assign scl_o[g+1] = tgt_if[g].scl_o;
    assign scl_oe[g+1] = tgt_if[g].scl_oe;
    assign sda_o[g+1] = tgt_if[g].sda_o;
    assign sda_oe[g+1] = tgt_if[g].sda_oe;
    assign tgt_if[g].scl_i = scl;
    assign tgt_if[g].sda_i = sda;
    assign tgt_if[g].contention_i = contention;
    assign tgt_if[g].rst_n = 1'b1;
    initial uvm_config_db#(virtual i3c_if)::set(null, "*", $sformatf("tgt_vif%0d", g), tgt_if[g]);
  end

  // DUT ---------------------------------------------------------------------
  logic [7:0] rx_data, tx_data;
  logic rx_valid, rx_end, rx_err, tx_last, tx_valid, tx_ready, tx_end;
  logic ibi_done, hj_done, req_ack, stall_err, rx_ovf, fsm_err, rst_periph, rst_chip, busy;
  logic [6:0] te_err;
  assign scl_o[3]  = 1'b1;
  assign scl_oe[3] = 1'b0;

  i3c_dut_wrap u_dut (
      .clk_i(clk),
      .rst_n_i(app_if.rst_n),
      .scl_i(scl),
      .sda_i(sda),
      .sda_o(sda_o[3]),
      .sda_oe(sda_oe[3]),
      .rx_data_o(rx_data),
      .rx_valid_o(rx_valid),
      .rx_ready_i(app_if.rx_ready),
      .rx_end_o(rx_end),
      .rx_err_o(rx_err),
      .tx_data_i(tx_data),
      .tx_last_i(tx_last),
      .tx_valid_i(tx_valid),
      .tx_ready_o(tx_ready),
      .tx_end_o(tx_end),
      .ibi_req_i(app_if.ibi_req),
      .ibi_mdb_i(app_if.ibi_mdb),
      .ibi_len_i(app_if.ibi_len),
      .ibi_payload_i(app_if.ibi_payload),
      .ibi_done_o(ibi_done),
      .hj_req_i(app_if.hj_req),
      .hj_done_o(hj_done),
      .req_ack_o(req_ack),
      .da_o(app_if.da),
      .da_vld_o(app_if.da_vld),
      .busy_o(busy),
      .te_err_o(te_err),
      .stall_err_o(stall_err),
      .rx_ovf_o(rx_ovf),
      .fsm_err_o(fsm_err),
      .rst_periph_o(rst_periph),
      .rst_chip_o(rst_chip)
  );

  vhdl_tgt_app u_app (
      .clk,
      .rx_data,
      .rx_valid,
      .rx_end,
      .rx_err,
      .tx_data,
      .tx_last,
      .tx_valid,
      .tx_ready,
      .tx_end,
      .ibi_done,
      .hj_done,
      .req_ack,
      .te_err,
      .stall_err,
      .rx_ovf,
      .fsm_err,
      .rst_periph,
      .rst_chip,
      .app(app_if)
  );

  initial begin
    app_if.rst_n = 1'b0;
    repeat (10) @(negedge clk);
    app_if.rst_n = 1'b1;
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "ctl_vif", ctl_if);
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    uvm_config_db#(virtual vhdl_tgt_app_if)::set(null, "*", "app_vif", app_if);
    run_test();
  end
endmodule
