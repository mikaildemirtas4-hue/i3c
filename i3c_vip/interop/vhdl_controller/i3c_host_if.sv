//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_host_if.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Command driver on the host ports of i3c_controller_core.
//                Drives on the falling clock edge and samples just before
//                the rising edge.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

interface i3c_host_if (
    input logic clk
);
  timeunit 1ns; timeprecision 1ps;

  import i3c_host_pkg::*;

  logic rst_n = 1'b0, enable = 1'b0;
  logic [11:0] t_od_low = 42, t_od_high = 8, t_pp_low = 8, t_pp_high = 8;
  logic [11:0] t_i2_low = 264, t_i2_high = 236, t_cond = 8, t_buf = 12;
  i3c_host_cmd_t cmd;
  logic cmd_valid = 1'b0, cmd_ready;
  logic rsp_valid, rsp_ready = 1'b0;
  logic [ 3:0] rsp_status;
  logic [15:0] rsp_len;
  logic [7:0] tx_data = 8'h00, rx_data;
  logic tx_valid = 1'b0, tx_ready, rx_valid, rx_ready = 1'b0;
  logic [6:0] daa_addr = 7'h00;
  logic daa_addr_valid = 1'b0, daa_valid;
  logic [ 63:0] daa_id;
  logic         ibi_en = 1'b1;
  logic [  6:0] ibi_addr;
  logic [127:0] ibi_accept = '0;  // by address
  logic [127:0] ibi_payload = '0;  // by address
  logic [  7:0] ibi_max = 8'd255;
  logic hj_accept = 1'b1, ibi_valid, ibi_ready = 1'b1;
  logic [9:0] ibi_data;
  logic ibi_ovf, busy, fsm_err, hold_err;

  i3c_host_data q = new();  // queues of the host side
  int unsigned  stall_percent = 0;  // random idle clocks on both data streams
  int unsigned fsm_errors = 0, ibi_lost = 0, hold_timeouts = 0;
  bit tx_hold = 0;  // host starves the write stream

  always @(negedge clk) begin
    // The strobes below belong to the last rising edge
    if (tx_valid && tx_ready) begin
      void'(q.wr_q.pop_front());
      tx_valid = 1'b0;
    end
    if (!tx_valid && q.wr_q.size() > 0 && !tx_hold && $urandom_range(99) >= stall_percent) begin
      tx_valid = 1'b1;
      tx_data  = q.wr_q[0];
    end else if (q.wr_q.size() == 0) begin
      tx_valid = 1'b0;
    end
    if (daa_valid) begin
      q.daa_ids.push_back(daa_id);
      q.daa_das.push_back(daa_addr);
      void'(q.daa_pool.pop_front());
    end
    daa_addr_valid = (q.daa_pool.size() > 0);
    daa_addr       = daa_addr_valid ? q.daa_pool[0] : 7'h00;
    if (fsm_err) fsm_errors++;
    if (ibi_ovf) ibi_lost++;
    if (hold_err) hold_timeouts++;
    rx_ready = ($urandom_range(99) >= stall_percent);
  end

  // Streams handshake on the rising edge; values are stable since the negedge
  always @(posedge clk) begin
    if (rx_valid && rx_ready) q.rd_q.push_back(rx_data);
    if (ibi_valid && ibi_ready) q.ibi_q.push_back(ibi_data);
  end

  task automatic run(i3c_host_cmd_t c, output logic [3:0] status, output int unsigned len);
    q.rd_q.delete();
    @(negedge clk);
    cmd       = c;
    cmd_valid = 1'b1;
    do @(negedge clk); while (!cmd_ready);
    cmd_valid = 1'b0;
    while (!rsp_valid) @(negedge clk);
    status    = rsp_status;
    len       = rsp_len;
    rsp_ready = 1'b1;
    @(negedge clk);
    rsp_ready = 1'b0;
    q.wr_q.delete();  // bytes a refused command did not take
    tx_valid = 1'b0;
  endtask
endinterface
