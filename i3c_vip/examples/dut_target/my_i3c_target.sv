//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : my_i3c_target.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Placeholder for the design under test of the target
//                example. Behavioral, not synthesizable. Supports RSTDAA,
//                ENTDAA as the only device, private writes and reads of 256
//                registers.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module my_i3c_target #(
    parameter logic [47:0] PID = 48'h0123_4567_89AB,
    parameter logic [ 7:0] BCR = 8'h06,
    parameter logic [ 7:0] DCR = 8'h00
) (
    input  logic scl_i,
    input  logic sda_i,
    output logic sda_o,
    output logic sda_oe
);
  timeunit 1ns; timeprecision 1ps;

  typedef enum {
    IDLE,
    HEADER,
    CCC,
    WRITE,
    READ,
    DAA_ID,
    DAA_ADDR
  } state_e;
  state_e state = IDLE, after_ack = IDLE;
  int          cnt = 0;  // SCL rising edges in this word
  logic [63:0] sh = 0;
  logic in_daa = 0, da_valid = 0, first = 0, release_on_rise = 0;
  logic [6:0] da = 0;
  logic [7:0] ptr = 0;
  logic [7:0] mem[256];
  wire [63:0] id = {PID, BCR, DCR};

  initial begin
    sda_o  = 1'b1;
    sda_oe = 1'b0;
  end

  always @(negedge sda_i)
    if (scl_i) begin  // START or Sr
      state  = HEADER;
      cnt    = 0;
      sda_oe = 1'b0;
    end

  always @(posedge sda_i)
    if (scl_i) begin  // STOP
      state  = IDLE;
      in_daa = 1'b0;
    end

  always @(posedge scl_i) begin
    sh = {sh[62:0], sda_i};
    cnt++;
    if (release_on_rise) begin
      release_on_rise = 0;
      #3ns sda_oe = 1'b0;
    end
  end

  task automatic drive(logic v, logic push_pull, logic until_rise);
    #8ns;
    sda_o = v;
    sda_oe = push_pull | ~v;
    release_on_rise = until_rise;
  endtask

  task automatic header();
    logic rnw = sh[0], ack = 1'b1;
    if (sh[7:0] == 8'hFC) after_ack = CCC;
    else if (sh[7:0] == 8'hFD && in_daa && !da_valid) after_ack = DAA_ID;
    else if (da_valid && sh[7:1] == da) after_ack = rnw ? READ : WRITE;
    else begin
      after_ack = IDLE;
      ack = 1'b0;
    end
    first = 1'b1;
    if (ack) drive(1'b0, 1'b0, !rnw);
  endtask

  always @(negedge scl_i) begin
    // A finished word changes the state first
    if (state == HEADER && cnt == 9) begin
      state = after_ack;
      cnt   = 0;
    end else if (state == CCC && cnt == 9) begin
      if (sh[8:1] == 8'h06) da_valid = 1'b0;
      if (sh[8:1] == 8'h07) in_daa = 1'b1;
      state = IDLE;
    end else if (state == WRITE && cnt == 9) begin
      if (first) ptr = sh[8:1];
      else begin
        mem[ptr] = sh[8:1];
        ptr++;
      end
      first = 1'b0;
      cnt   = 0;
    end else if (state == READ && cnt == 9) begin
      ptr++;
      cnt = 0;
    end else if (state == DAA_ID && cnt == 64) begin
      state = DAA_ADDR;
      cnt   = 0;
      #8ns sda_oe = 1'b0;
    end else if (state == DAA_ADDR && cnt == 9) begin
      state = IDLE;
    end
    // Then the next bit is driven
    case (state)
      HEADER: if (cnt == 8) header();
      READ:
      if (cnt < 8) drive(mem[ptr][7-cnt], 1'b1, 1'b0);
      else drive(1'b1, 1'b1, 1'b1);  // T = 1, more data
      DAA_ID: drive(id[63-cnt], 1'b0, 1'b0);
      DAA_ADDR:
      if (cnt == 8 && sh[0] == ~^sh[7:1]) begin
        da       = sh[7:1];
        da_valid = 1'b1;
        drive(1'b0, 1'b0, 1'b1);
      end
      default: ;
    endcase
  end
endmodule
