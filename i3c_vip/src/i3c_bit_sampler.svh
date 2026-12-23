//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_bit_sampler.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Turns SCL and SDA activity into bits, START and STOP.
//                Shared by the target model and the monitor.
//                next() returns at the SCL falling edge that ends a bit, or
//                as soon as SDA changes while SCL is high. pending_bit tells
//                whether an SCL rising edge was seen since the previous
//                event. A START or STOP is always preceded by such an edge,
//                except at the start of a frame.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_bit_sampler extends uvm_object;
  virtual i3c_if vif;

  bit            pending_bit;  // an SCL rise happened in this call
  bit            value;  // SDA at that rise
  realtime       t_low;  // SCL low time before the rise
  realtime       t_high;  // SCL high time after the rise (valid for BIT)
  realtime       t_setup;  // SDA stable before the rise
  realtime       t_rise;
  realtime       t_fall;  // last SCL falling edge
  realtime       t_sda;  // last SDA change
  int            sda_falls;  // SDA activity while SCL was low, before the rise
  int            sda_rises;

  // Target only: actions tied to the SCL rising edge
  bit            release_on_rise                                                = 0;
  realtime       release_delay                                                  = 0;

  `uvm_object_utils(i3c_bit_sampler)

  function new(string name = "i3c_bit_sampler");
    super.new(name);
  endfunction

  task next(output i3c_event_e ev);
    logic sda_q, scl_q;
    pending_bit = 0;
    sda_falls   = 0;
    sda_rises   = 0;
    sda_q       = vif.sda_i;
    scl_q       = vif.scl_i;
    // Low phase
    while (scl_q !== 1'b1) begin
      @(vif.scl_i or vif.sda_i or vif.rst_n);
      if (vif.rst_n === 1'b0) begin
        ev = I3C_EV_RESET;
        return;
      end
      if (vif.sda_i !== sda_q) begin
        // A change in the same step as the rise belongs to the low phase
        t_sda = $realtime;
        if (vif.sda_i === 1'b0) sda_falls++;
        else sda_rises++;
        sda_q = vif.sda_i;
      end
      if (vif.scl_i === 1'b1) begin
        pending_bit = 1;
        value       = (sda_q === 1'b1);
        t_rise      = $realtime;
        t_low       = t_rise - t_fall;
        t_setup     = t_rise - t_sda;
      end
      scl_q = vif.scl_i;
    end
    if (pending_bit && release_on_rise) begin
      release_on_rise = 0;
      #(release_delay);
      vif.sda_release();
    end
    // High phase
    forever begin
      if (vif.rst_n === 1'b0) begin
        ev = I3C_EV_RESET;
        return;
      end
      if (vif.scl_i !== 1'b1) begin
        t_fall = $realtime;
        t_high = t_fall - t_rise;
        if (vif.sda_i !== sda_q) t_sda = t_fall;
        ev = I3C_EV_BIT;
        return;
      end
      if (vif.sda_i !== sda_q) begin
        t_sda = $realtime;
        ev = (vif.sda_i === 1'b0) ? I3C_EV_START : I3C_EV_STOP;
        return;
      end
      @(vif.scl_i or vif.sda_i or vif.rst_n);
    end
  endtask
endclass
