//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_coverage.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Functional coverage. Sampled from decoded bus segments
//                only, so it is valid whether controller and target are VIP
//                models or designs under test.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

// Covergroups are part of the VIP by default. With I3C_NO_COVERGROUPS defined,
// the VIP also loads in a simulator whose license does not include them.
class i3c_coverage extends uvm_subscriber #(i3c_bus_seg);
`ifndef I3C_NO_COVERGROUPS
  protected i3c_seg_kind_e prev_kind   = I3C_SEG_BCAST;
  protected bit            prev_stop   = 1;
  protected int            daa_devices = 0;

  // COV-01 segment kinds, acknowledge and boundaries
  covergroup cg_segment with function sample (i3c_seg_kind_e kind, bit ack, bit by_stop, bit s);
    option.per_instance = 1;
    cp_kind: coverpoint kind {
      bins bcast = {I3C_SEG_BCAST};
      bins ccc = {I3C_SEG_CCC};
      bins ccc_direct = {I3C_SEG_CCC_DIRECT};
      bins daa = {I3C_SEG_DAA};
      bins priv = {I3C_SEG_PRIVATE};
      bins i2c = {I3C_SEG_I2C};
      bins ibi = {I3C_SEG_IBI};
      bins hot_join = {I3C_SEG_HOT_JOIN};
      bins hdr_exit = {I3C_SEG_HDR_EXIT};
      bins tgt_reset = {I3C_SEG_TARGET_RESET};
    }
    cp_ack: coverpoint ack {bins nack = {0}; bins ack = {1};}
    cp_end: coverpoint by_stop {bins sr = {0}; bins p = {1};}
    cp_start: coverpoint s {bins sr = {0}; bins s = {1};}
  endgroup

  // COV-02 private and I2C data transfers
  covergroup cg_transfer with function sample (
      bit is_i2c, bit rnw, bit ack, int unsigned len, bit [6:0] addr
  );
    option.per_instance = 1;
    cp_i2c: coverpoint is_i2c {bins i3c = {0}; bins i2c = {1};}
    cp_rnw: coverpoint rnw {bins wr = {0}; bins rd = {1};}
    cp_ack: coverpoint ack {bins nack = {0}; bins ack = {1};}
    cp_len: coverpoint len {
      bins zero = {0};
      bins one = {1};
      bins two = {2};
      bins few = {[3 : 7]};
      bins middle = {[8 : 31]};
      bins many = {[32 : 255]};
    }
    cp_addr: coverpoint addr {
      bins low = {[7'h08 : 7'h1F]}; bins mid = {[7'h20 : 7'h57]}; bins high = {[7'h58 : 7'h77]};
    }
    x_mode_dir: cross cp_i2c, cp_rnw, cp_ack;
  endgroup

  // COV-03 end of private reads
  covergroup cg_read_end with function sample (bit target_ended, bit aborted);
    option.per_instance = 1;
    cp_target: coverpoint target_ended {bins yes = {1};}
    cp_abort: coverpoint aborted {bins yes = {1};}
  endgroup

  // COV-04 CCC codes
  covergroup cg_ccc with function sample (bit [7:0] code, bit ack);
    option.per_instance = 1;
    cp_bcast: coverpoint code {
      bins enec = {CCC_ENEC_B};
      bins disec = {CCC_DISEC_B};
      bins entas[] = {[CCC_ENTAS0_B : CCC_ENTAS3_B]};
      bins rstdaa = {CCC_RSTDAA_B};
      bins entdaa = {CCC_ENTDAA};
      bins setmwl = {CCC_SETMWL_B};
      bins setmrl = {CCC_SETMRL_B};
      bins enthdr = {[CCC_ENTHDR0 : CCC_ENTHDR7]};
      bins setaasa = {CCC_SETAASA};
      bins rstact = {CCC_RSTACT_B};
    }
    cp_direct_set: coverpoint code {
      bins enec = {CCC_ENEC_D};
      bins disec = {CCC_DISEC_D};
      bins setdasa = {CCC_SETDASA};
      bins setnewda = {CCC_SETNEWDA};
      bins setmwl = {CCC_SETMWL_D};
      bins setmrl = {CCC_SETMRL_D};
      bins rstact = {CCC_RSTACT_D};
    }
    cp_direct_get: coverpoint code {
      bins getmwl = {CCC_GETMWL};
      bins getmrl = {CCC_GETMRL};
      bins getpid = {CCC_GETPID};
      bins getbcr = {CCC_GETBCR};
      bins getdcr = {CCC_GETDCR};
      bins getstatus = {CCC_GETSTATUS};
      bins getmxds = {CCC_GETMXDS};
      bins getcaps = {CCC_GETCAPS};
    }
    cp_ack: coverpoint ack {bins nack = {0}; bins ack = {1};}
  endgroup

  // COV-05 address assignment
  covergroup cg_daa with function sample (int devices, bit parity_error);
    option.per_instance = 1;
    cp_devices: coverpoint devices {bins one = {1}; bins two = {2}; bins more = {[3 : 63]};}
    cp_parity: coverpoint parity_error {bins good = {0}; bins bad = {1};}
  endgroup

  // COV-06 target requests
  covergroup cg_request with function sample (bit hot_join, bit ack, int unsigned payload);
    option.per_instance = 1;
    cp_kind: coverpoint hot_join {bins ibi = {0}; bins hj = {1};}
    cp_ack: coverpoint ack {bins nack = {0}; bins ack = {1};}
    cp_len: coverpoint payload {bins none = {0}; bins mdb = {1}; bins more = {[2 : 255]};}
    x_kind_ack: cross cp_kind, cp_ack;
  endgroup

  // COV-07 errors seen on the bus
  covergroup cg_error with function sample (i3c_seg_kind_e kind);
    option.per_instance = 1;
    cp_parity: coverpoint kind {
      bins ccc = {I3C_SEG_CCC};
      bins direct = {I3C_SEG_CCC_DIRECT};
      bins private_wr = {I3C_SEG_PRIVATE};
      bins daa = {I3C_SEG_DAA};
    }
  endgroup

  // COV-08 order of segments inside a frame
  covergroup cg_order with function sample (i3c_seg_kind_e a, i3c_seg_kind_e b);
    option.per_instance = 1;
    cp_after_priv: coverpoint b iff (a == I3C_SEG_PRIVATE) {
      bins priv = {I3C_SEG_PRIVATE}; bins ccc = {I3C_SEG_CCC};
    }
    cp_after_ccc: coverpoint b iff (a == I3C_SEG_CCC_DIRECT) {
      bins direct = {I3C_SEG_CCC_DIRECT}; bins bcast = {I3C_SEG_BCAST}; bins ccc = {I3C_SEG_CCC};
    }
    cp_after_ibi: coverpoint b iff (a == I3C_SEG_IBI) {
      bins bcast = {I3C_SEG_BCAST}; bins ccc = {I3C_SEG_CCC};
    }
  endgroup

  // COV-09 push-pull clock rate
  covergroup cg_speed with function sample (int khz);
    option.per_instance = 1;
    cp_khz: coverpoint khz {
      bins slow = {[1 : 3999]}; bins mid = {[4000 : 9999]}; bins fast = {[10000 : 12900]};
    }
  endgroup

  `uvm_component_utils(i3c_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_segment  = new();
    cg_transfer = new();
    cg_read_end = new();
    cg_ccc      = new();
    cg_daa      = new();
    cg_request  = new();
    cg_error    = new();
    cg_order    = new();
    cg_speed    = new();
  endfunction

  virtual function void write(i3c_bus_seg t);
    cg_segment.sample(t.kind, t.ack, t.ended_by_stop, t.after_start);
    if (!prev_stop) cg_order.sample(prev_kind, t.kind);
    if (t.parity_error) cg_error.sample(t.kind);
    case (t.kind)
      I3C_SEG_PRIVATE, I3C_SEG_I2C: begin
        cg_transfer.sample(t.kind == I3C_SEG_I2C, t.dir, t.ack, t.data.size(), t.addr);
        if (t.kind == I3C_SEG_PRIVATE && t.dir == I3C_READ && t.ack)
          cg_read_end.sample(t.target_ended, t.read_aborted);
        if (t.kind == I3C_SEG_PRIVATE && t.data.size() > 0 && t.min_period > 0)
          cg_speed.sample(int'(1.0e6 / t.min_period));
      end
      I3C_SEG_CCC: cg_ccc.sample(t.ccc, t.ack);
      I3C_SEG_CCC_DIRECT: cg_ccc.sample(t.ccc, t.ack);
      I3C_SEG_DAA:
      if (t.ack) begin
        if (t.da_ack) daa_devices++;
        cg_daa.sample(daa_devices, t.parity_error);
      end
      I3C_SEG_IBI, I3C_SEG_HOT_JOIN:
      cg_request.sample(t.kind == I3C_SEG_HOT_JOIN, t.ack, t.data.size());
      default: ;
    endcase
    if (t.ended_by_stop) daa_devices = 0;
    prev_kind = t.kind;
    prev_stop = t.ended_by_stop;
  endfunction

  virtual function real total();
    return (cg_segment.get_inst_coverage() + cg_transfer.get_inst_coverage() +
            cg_read_end.get_inst_coverage() + cg_ccc.get_inst_coverage() +
            cg_daa.get_inst_coverage() + cg_request.get_inst_coverage() +
            cg_error.get_inst_coverage() + cg_order.get_inst_coverage() +
            cg_speed.get_inst_coverage()) / 9.0;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("I3C_COV", $sformatf("Functional coverage of this run: %0.1f %%", total()), UVM_LOW)
  endfunction
`else
  `uvm_component_utils(i3c_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void write(i3c_bus_seg t);
  endfunction

  virtual function real total();
    return 0.0;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("I3C_COV", "Compiled without covergroups, no functional coverage", UVM_LOW)
  endfunction
`endif
endclass
