//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : vhdl_ctl_top.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Bench: VHDL controller, four VIP targets and the VIP
//                monitor on one bus.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module vhdl_ctl_top;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  import vhdl_ctl_test_pkg::*;

  localparam int NT = 4;
  localparam int N = NT + 1;

  i3c_if tgt_if[NT] ();
  i3c_if mon_if ();
  logic clk = 1'b0;
  always #2.5ns clk = ~clk;  // 200 MHz
  i3c_host_if host (.clk);

  logic [N-1:0] scl_o, scl_oe, sda_o, sda_oe;
  logic scl, sda, contention;
  i3c_bus #(
      .N(N),
      .PULLUP_RISE(5ns)
  ) u_bus (
      .*
  );

  assign mon_if.scl_i = scl;
  assign mon_if.sda_i = sda;
  assign mon_if.contention_i = contention;
  assign mon_if.rst_n = 1'b1;

  for (genvar g = 0; g < NT; g++) begin : g_tgt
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

  i3c_ctl_wrap u_dut (
      .clk_i(clk),
      .rst_n_i(host.rst_n),
      .enable_i(host.enable),
      .t_od_low_i(host.t_od_low),
      .t_od_high_i(host.t_od_high),
      .t_pp_low_i(host.t_pp_low),
      .t_pp_high_i(host.t_pp_high),
      .t_i2_low_i(host.t_i2_low),
      .t_i2_high_i(host.t_i2_high),
      .t_cond_i(host.t_cond),
      .t_buf_i(host.t_buf),
      .cmd_valid_i(host.cmd_valid),
      .cmd_ready_o(host.cmd_ready),
      .cmd_op_i(host.cmd.op),
      .cmd_addr_i(host.cmd.addr),
      .cmd_rnw_i(host.cmd.rnw),
      .cmd_i2c_i(host.cmd.i2c),
      .cmd_hdr7e_i(host.cmd.hdr7e),
      .cmd_stop_i(host.cmd.stop),
      .cmd_ccc_en_i(host.cmd.ccc_en),
      .cmd_ccc_i(host.cmd.ccc),
      .cmd_db_en_i(host.cmd.db_en),
      .cmd_db_i(host.cmd.db),
      .cmd_len_i(host.cmd.len),
      .rsp_valid_o(host.rsp_valid),
      .rsp_ready_i(host.rsp_ready),
      .rsp_status_o(host.rsp_status),
      .rsp_len_o(host.rsp_len),
      .tx_data_i(host.tx_data),
      .tx_valid_i(host.tx_valid),
      .tx_ready_o(host.tx_ready),
      .rx_data_o(host.rx_data),
      .rx_valid_o(host.rx_valid),
      .rx_ready_i(host.rx_ready),
      .daa_addr_i(host.daa_addr),
      .daa_addr_valid_i(host.daa_addr_valid),
      .daa_valid_o(host.daa_valid),
      .daa_id_o(host.daa_id),
      .ibi_en_i(host.ibi_en),
      .ibi_addr_o(host.ibi_addr),
      .ibi_accept_i(host.ibi_accept[host.ibi_addr]),
      .ibi_payload_i(host.ibi_payload[host.ibi_addr]),
      .ibi_max_i(host.ibi_max),
      .hj_accept_i(host.hj_accept),
      .ibi_valid_o(host.ibi_valid),
      .ibi_ready_i(host.ibi_ready),
      .ibi_data_o(host.ibi_data),
      .ibi_ovf_o(host.ibi_ovf),
      .busy_o(host.busy),
      .fsm_err_o(host.fsm_err),
      .hold_err_o(host.hold_err),
      .scl_i(scl),
      .sda_i(sda),
      .scl_o(scl_o[0]),
      .scl_oe(scl_oe[0]),
      .sda_o(sda_o[0]),
      .sda_oe(sda_oe[0])
  );

  initial begin
    repeat (10) @(negedge clk);
    host.rst_n  = 1'b1;
    host.enable = 1'b1;
  end

  initial begin
    uvm_config_db#(virtual i3c_if)::set(null, "*", "mon_vif", mon_if);
    uvm_config_db#(virtual i3c_host_if)::set(null, "*", "host_vif", host);
    run_test();
  end
endmodule
