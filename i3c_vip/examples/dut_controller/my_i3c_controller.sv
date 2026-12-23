//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : my_i3c_controller.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Placeholder for the design under test of the controller
//                example. Behavioral, not synthesizable. After reset it
//                sends ENTDAA for one device, writes 8'hA5 to register
//                8'h10, reads it back and stops.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

module my_i3c_controller (
    input  logic       rst_n,
    input  logic       scl_i,
    input  logic       sda_i,
    output logic       scl_o,
    output logic       scl_oe,
    output logic       sda_o,
    output logic       sda_oe,
    output logic       done,
    output logic [7:0] rdata
);
  timeunit 1ns; timeprecision 1ps;
  localparam logic [6:0] DA = 7'h30;

  assign scl_oe = 1'b1;

  // One SCL period. od: open drain with a long low phase. take: after a low
  // level sampled at the rising edge, the controller holds SDA low itself.
  task automatic cycle(input logic v, input logic od, output logic seen, input logic take = 0);
    #6ns;
    sda_o  = od ? 1'b0 : v;
    sda_oe = od ? ~v : 1'b1;
    if (od) #204ns;
    else #34ns;
    scl_o = 1'b1;
    seen  = sda_i;
    #1ns;
    if (take && !seen) begin
      sda_o  = 1'b0;
      sda_oe = 1'b1;
    end
    #39ns;
    scl_o = 1'b0;
  endtask

  task automatic start();  // START or Sr
    if (!scl_o) begin
      #6ns sda_o = 1'b1;
      sda_oe = 1'b1;
      #34ns scl_o = 1'b1;
    end
    #40ns sda_o = 1'b0;
    sda_oe = 1'b1;
    #40ns scl_o = 1'b0;
  endtask

  task automatic stop();
    #6ns sda_o = 1'b0;
    sda_oe = 1'b1;
    #34ns scl_o = 1'b1;
    #40ns sda_oe = 1'b0;
    #100ns;
  endtask

  task automatic header(input logic [6:0] a, input logic rnw, output logic ack);
    logic x;
    for (int i = 6; i >= 0; i--) cycle(a[i], 1'b1, x);
    cycle(rnw, 1'b1, x);
    cycle(1'b1, 1'b1, x, !rnw);
    ack = !x;
  endtask

  task automatic write_byte(input logic [7:0] d);
    logic x;
    for (int i = 7; i >= 0; i--) cycle(d[i], 1'b0, x);
    cycle(~^d, 1'b0, x);
  endtask

  initial begin
    logic ack, x;
    done   = 1'b0;
    rdata  = 8'h00;
    scl_o  = 1'b1;
    sda_o  = 1'b1;
    sda_oe = 1'b0;
    wait (rst_n === 1'b0);
    wait (rst_n === 1'b1);
    #1us;
    // ENTDAA, one round
    start();
    header(7'h7E, 1'b0, ack);
    write_byte(8'h07);
    start();
    header(7'h7E, 1'b1, ack);
    for (int i = 0; i < 64; i++) cycle(1'b1, 1'b1, x);
    for (int i = 6; i >= 0; i--) cycle(DA[i], 1'b1, x);
    cycle(~^DA, 1'b1, x);
    cycle(1'b1, 1'b1, x, 1'b1);
    stop();
    // Register write
    start();
    header(7'h7E, 1'b0, ack);
    start();
    header(DA, 1'b0, ack);
    write_byte(8'h10);
    write_byte(8'hA5);
    stop();
    // Register read, one byte, ended by the controller during T = 1
    start();
    header(7'h7E, 1'b0, ack);
    start();
    header(DA, 1'b0, ack);
    write_byte(8'h10);
    start();
    header(DA, 1'b1, ack);
    for (int i = 7; i >= 0; i--) cycle(1'b1, 1'b1, rdata[i]);
    #6ns sda_oe = 1'b0;
    #34ns scl_o = 1'b1;
    #40ns sda_o = 1'b0;
    sda_oe = 1'b1;  // Sr ends the read
    #40ns scl_o = 1'b0;
    stop();
    done = 1'b1;
  end
endmodule
