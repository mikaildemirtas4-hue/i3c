//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : vhdl_tgt_app.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Application behind i3c_target_core: 256-byte register file.
//                The first byte of a write sets the pointer. The test raises
//                requests through vhdl_tgt_app_if.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

interface vhdl_tgt_app_if;
  logic        ibi_req = 0;
  logic [ 7:0] ibi_mdb = 0;
  logic [ 7:0] ibi_len = 0;  // bytes after the mandatory byte
  logic [31:0] ibi_payload = 0;
  logic        hj_req = 0;
  logic        rx_ready = 1;
  logic        tx_enable = 1;
  int          read_len = 0;  // 0: the application never ends a read
  logic        rst_n = 0;
  // Observed
  logic        da_vld;
  logic [ 6:0] da;
  int ibi_acked = 0, ibi_refused = 0, hj_acked = 0, hj_refused = 0;
  int te_count[7] = '{default: 0};
  int periph_resets = 0, chip_resets = 0, overflows = 0, stalls = 0, fsm_errors = 0;
  logic [7:0] mem[256];
endinterface

module vhdl_tgt_app (
    input  logic                 clk,
    input  logic           [7:0] rx_data,
    input  logic                 rx_valid,
    rx_end,
    rx_err,
    output logic           [7:0] tx_data,
    output logic                 tx_last,
    tx_valid,
    input  logic                 tx_ready,
    tx_end,
    input  logic                 ibi_done,
    hj_done,
    req_ack,
    input  logic           [6:0] te_err,
    input  logic                 stall_err,
    rx_ovf,
    fsm_err,
    rst_periph,
    rst_chip,
           vhdl_tgt_app_if       app
);
  logic [7:0] ptr = 0;
  logic       first = 1;
  int         rd_idx = 0;

  initial for (int i = 0; i < 256; i++) app.mem[i] = 0;

  assign tx_data  = app.mem[ptr];
  assign tx_valid = app.tx_enable;
  assign tx_last  = (app.read_len != 0) && (rd_idx + 1 >= app.read_len);

  always @(posedge clk) begin
    if (rx_valid) begin
      if (first) ptr <= rx_data;
      else begin
        app.mem[ptr] <= rx_data;
        ptr <= ptr + 1'b1;
      end
      first <= 1'b0;
    end
    if (rx_end) first <= 1'b1;
    if (tx_ready) begin
      ptr    <= ptr + 1'b1;
      rd_idx <= rd_idx + 1;
    end
    if (tx_end) rd_idx <= 0;
    if (ibi_done) begin
      if (req_ack) begin
        app.ibi_acked <= app.ibi_acked + 1;
        app.ibi_req   <= 1'b0;
      end else app.ibi_refused <= app.ibi_refused + 1;
    end
    if (hj_done) begin
      if (req_ack) begin
        app.hj_acked <= app.hj_acked + 1;
        app.hj_req   <= 1'b0;
      end else app.hj_refused <= app.hj_refused + 1;
    end
    for (int i = 0; i < 7; i++) if (te_err[i]) app.te_count[i] <= app.te_count[i] + 1;
    if (rst_periph) app.periph_resets <= app.periph_resets + 1;
    if (rst_chip) app.chip_resets <= app.chip_resets + 1;
    if (rx_ovf) app.overflows <= app.overflows + 1;
    if (stall_err) app.stalls <= app.stalls + 1;
    if (fsm_err) app.fsm_errors <= app.fsm_errors + 1;
  end
endmodule
