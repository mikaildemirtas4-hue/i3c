//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_timing.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Timing sets. i3c_timing holds what the agents drive,
//                i3c_limits holds what the checker accepts.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

class i3c_timing extends uvm_object;
  // Push-pull SDR
  realtime pp_low      = 40ns;
  realtime pp_high     = 40ns;
  // Open drain
  realtime od_low      = 210ns;
  realtime od_high     = 40ns;
  realtime init_high   = 210ns;  // first 7'h7E header after power-up
  realtime init_cas    = 210ns;  // START hold of that header
  // SDA change after SCL falling edge, controller / target
  realtime ctl_hold    = 6ns;
  realtime tgt_sco     = 8ns;  // clock to data out
  realtime tgt_release = 3ns;  // release after SCL rising edge (ACK, T-bit)
  realtime ctl_overlap = 1ns;  // controller takes SDA over after SCL rises
  // START / Sr / STOP
  realtime cas         = 40ns;  // START to SCL low
  realtime cbp         = 40ns;  // SCL high to STOP
  realtime cbsr        = 40ns;  // SCL high to Sr
  realtime casr        = 40ns;  // Sr to SCL low
  realtime buf_free    = 60ns;  // STOP to next START
  // Bus conditions
  realtime aval        = 1us;  // bus available, target may request
  realtime idle        = 200us;  // bus idle, hot-join allowed
  // Legacy I2C
  realtime i2c_low     = 1320ns;
  realtime i2c_high    = 1180ns;
  realtime i2c_hold    = 100ns;
  realtime i2c_sco     = 100ns;
  realtime i2c_su_sta  = 620ns;
  realtime i2c_hd_sta  = 620ns;
  realtime i2c_su_sto  = 620ns;
  realtime i2c_buf     = 1320ns;
  // Guards
  realtime stretch_max = 50us;  // I2C clock stretch limit

  `uvm_object_utils(i3c_timing)

  function new(string name = "i3c_timing");
    super.new(name);
  endfunction

  // Sets the push-pull clock. duty is the high part in percent.
  virtual function void set_sdr_mhz(real mhz, real duty = 50.0);
    realtime t = 1000.0 / mhz * 1ns;
    pp_high = t * duty / 100.0;
    pp_low  = t - pp_high;
    if (ctl_hold > pp_low / 3.0) ctl_hold = pp_low / 3.0;
  endfunction

  virtual function void set_i2c_speed(i3c_i2c_speed_e s);
    if (s == I3C_I2C_FMP) begin
      i2c_low    = 520ns;
      i2c_high   = 480ns;
      i2c_hold   = 60ns;
      i2c_sco = 60ns;
      i2c_su_sta = 270ns;
      i2c_hd_sta = 270ns;
      i2c_su_sto = 270ns;
      i2c_buf    = 520ns;
    end else begin
      i2c_low    = 1320ns;
      i2c_high   = 1180ns;
      i2c_hold  = 100ns;
      i2c_sco = 100ns;
      i2c_su_sta = 620ns;
      i2c_hd_sta = 620ns;
      i2c_su_sto = 620ns;
      i2c_buf    = 1320ns;
    end
  endfunction
endclass

class i3c_limits extends uvm_object;
  realtime eps        = 0.01ns;  // rounding margin
  realtime scl_period = 77.5ns;  // 12.9 MHz
  realtime scl_low    = 24ns;
  realtime scl_high   = 24ns;
  realtime od_low     = 200ns;
  realtime su_pp      = 3ns;
  realtime cas        = 38.4ns;
  realtime cbp        = 19.2ns;
  realtime cbsr       = 19.2ns;
  realtime buf_free   = 38.4ns;  // pure bus; use 500 ns or 1.3 us on a mixed bus
  realtime handoff    = 12ns;  // tolerated driver overlap on SDA while SCL is low
  realtime i2c_low    = 1300ns;
  realtime i2c_high   = 600ns;
  realtime i2c_su_dat = 100ns;

  `uvm_object_utils(i3c_limits)

  function new(string name = "i3c_limits");
    super.new(name);
  endfunction

  virtual function void set_i2c_speed(i3c_i2c_speed_e s);
    if (s == I3C_I2C_FMP) begin
      i2c_low = 500ns;
      i2c_high = 260ns;
      i2c_su_dat = 50ns;
    end else begin
      i2c_low = 1300ns;
      i2c_high = 600ns;
      i2c_su_dat = 100ns;
    end
  endfunction
endclass
