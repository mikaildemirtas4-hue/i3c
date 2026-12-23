//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_transfer_tests.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Tests of private transfers, bus speed and legacy I2C
//                transfers.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// Refuses the third byte of a write
class i3c_nack_app extends i3c_target_app;
  function new(string name = "i3c_nack_app");
    super.new(name);
  endfunction
  virtual function bit write_byte(bit [7:0] d);
    void'(super.write_byte(d));
    return wr_idx < 3;
  endfunction
endclass

class i3c_smoke_test extends i3c_base_test;
  `uvm_component_utils(i3c_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    covers("001");
    covers("002");
    covers("010");
    covers("080");
    init_bus();
    c.priv_write(da[0], b3(8'h20, 8'hA5, 8'h5A));
    expect_eq(c.it.status, I3C_ST_OK, "write status");
    c.reg_read(da[0], b1(8'h20), 2, d);
    expect_eq(d.size(), 2, "bytes read");
    expect_eq({d[0], d[1]}, 16'hA55A, "data read back");
    expect_eq(app[0].mem[8'h20], 8'hA5, "target register");
  endtask
endclass

class i3c_private_test extends i3c_base_test;
  `uvm_component_utils(i3c_private_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q   d;
    int unsigned lens[7] = '{1, 2, 3, 8, 33, 100, 200};
    covers("010");
    covers("011");
    covers("012");
    covers("013");
    covers("014");
    covers("015");
    covers("016");
    covers("017");
    covers("082");
    init_bus();
    foreach (lens[i]) begin
      d = ramp(lens[i], 8'(i * 16));
      d.push_front(8'h00);
      c.priv_write(da[1], d, i[0]);
      c.reg_read(da[1], b1(8'h00), lens[i], d);
      expect_eq(d.size(), lens[i], "read length");
      foreach (d[k]) expect_eq(d[k], (i * 16 + k) & 255, "read data");
      // The controller stopped a target that had more to send
      expect_true(!c.it.segs[1].target_ended, "read ended by the controller");
    end
    // Read ended by the target
    app[0].read_len = 3;
    c.reg_read(da[0], b1(8'h00), 10, d);
    expect_eq(d.size(), 3, "bytes before T = 0");
    expect_true(c.it.segs[1].target_ended, "read ended by the target");
    app[0].read_len = 0;
    // MRL of device 2 is 16
    c.reg_read(da[2], b1(8'h00), 40, d);
    expect_eq(d.size(), 16, "read limited by MRL");
    // One frame, three targets, both directions
    void'(c.make(I3C_OP_PRIVATE));
    c.it.segs.push_back(i3c_seg::wr(da[0], b3(8'h40, 8'h11, 8'h22)));
    c.it.segs.push_back(i3c_seg::wr(da[1], b2(8'h40, 8'h33)));
    c.it.segs.push_back(i3c_seg::rd(da[2], 4));
    c.it.segs.push_back(i3c_seg::wr(da[0], b1(8'h40)));
    c.it.segs.push_back(i3c_seg::rd(da[0], 2));
    c.send();
    expect_eq({c.it.segs[4].data[0], c.it.segs[4].data[1]}, 16'h1122, "combined frame read");
    // Two items joined by a Repeated START
    void'(c.make(I3C_OP_PRIVATE));
    c.it.no_stop = 1;
    c.it.segs.push_back(i3c_seg::wr(da[1], b1(8'h40)));
    c.send();
    void'(c.make(I3C_OP_PRIVATE));
    c.it.use_7e = 0;
    c.it.segs.push_back(i3c_seg::rd(da[1], 1));
    c.send();
    expect_eq(c.it.segs[0].data[0], 8'h33, "read after joined write");
    // Nobody at this address
    c.priv_write(7'h33, b1(8'h00));
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "status for an absent address");
    // A limit of zero means unlimited
    c.ccc_set(CCC_SETMRL_D, da[2], b2(0, 0));
    c.reg_read(da[2], b1(8'h00), 40, d);
    expect_eq(d.size(), 40, "read without MRL");
    // Random NACK
    cfg.tgt[0].nack_percent = 100;
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "status for a busy target");
    cfg.tgt[0].nack_percent = 0;
    c.priv_read(da[0], 1, d);
    expect_eq(c.it.status, I3C_ST_OK, "status after the target is ready");
  endtask
endclass

class i3c_speed_test extends i3c_base_test;
  `uvm_component_utils(i3c_speed_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    real mhz[6] = '{12.9, 12.5, 10.0, 6.0, 2.0, 0.5};
    covers("018");
    init_bus();
    foreach (mhz[i]) begin
      realtime t0;
      cfg.ctl.timing = new("t");
      cfg.ctl.timing.set_sdr_mhz(mhz[i], (i == 1) ? 40.0 : 50.0);
      c.priv_write(da[0], b3(8'h00, 8'(i), ~8'(i)));
      t0 = $realtime;
      c.reg_read(da[0], b1(8'h00), 2, d);
      expect_eq({d[0], d[1]}, {8'(i), ~8'(i)}, "data at another clock rate");
    end
  endtask
endclass

class i3c_i2c_test extends i3c_base_test;
  `uvm_component_utils(i3c_i2c_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  virtual task body();
    i3c_byte_q d;
    covers("020");
    covers("021");
    covers("022");
    covers("023");
    covers("024");
    // Before address assignment an I3C target answers as an I2C target
    c.i2c_write(7'h50, b3(8'h10, 8'hDE, 8'hAD));
    expect_eq(c.it.status, I3C_ST_OK, "I2C write to an I3C target");
    c.reg_read(7'h50, b1(8'h10), 2, d, 1, 0);
    expect_eq({d[0], d[1]}, 16'hDEAD, "I2C read from an I3C target");
    c.i2c_write(7'h50, b3(8'h12, 8'hBE, 8'hEF), 1);  // through 7'h7E
    c.reg_read(7'h50, b1(8'h10), 4, d, 1, 1);
    expect_eq({d[0], d[1], d[2], d[3]}, 32'hDEADBEEF, "I2C read through 7'h7E");
    init_bus();
    // The static address is gone, the legacy device stays
    c.i2c_write(7'h50, b1(8'h00));
    expect_eq(c.it.status, I3C_ST_ADDR_NACK, "static address after ENTDAA");
    c.reg_read(7'h50, b1(0), 1, d, 1, 0);
    expect_true(!c.it.segs[1].ack, "read of an absent I2C address");
    c.i2c_write(7'h29, b3(8'h00, 8'h12, 8'h34));
    cfg.tgt[3].i2c_stretch_percent = 100;
    c.reg_read(7'h29, b1(8'h00), 2, d, 1, 0);
    expect_eq({d[0], d[1]}, 16'h1234, "read with clock stretching");
    cfg.tgt[3].i2c_stretch_percent = 0;
    // Mixed bus: I3C traffic between I2C transfers
    c.priv_write(da[0], b2(8'h01, 8'h77));
    // Fast-mode plus
    cfg.ctl.timing.set_i2c_speed(I3C_I2C_FMP);
    cfg.limits.set_i2c_speed(I3C_I2C_FMP);
    foreach (cfg.tgt[i]) cfg.tgt[i].timing.set_i2c_speed(I3C_I2C_FMP);
    c.reg_read(7'h29, b1(8'h00), 2, d, 1, 0);
    expect_eq({d[0], d[1]}, 16'h1234, "read at 1 MHz");
    nack_data();
  endtask

  // An application that refuses the third byte
  virtual task nack_data();
    i3c_nack_app n = new("n");
    env.tgt[3].drv.app = n;
    c.i2c_write(7'h29, ramp(6));
    expect_eq(c.it.status, I3C_ST_DATA_NACK, "status after a data NACK");
    expect_eq(c.it.segs[0].n_bytes, 3, "bytes sent before the NACK");
  endtask
endclass
