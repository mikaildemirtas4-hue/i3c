//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_vip_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Top package of the VIP. Import this package to use the
//                agents, sequences, checker, scoreboard, coverage and
//                register adapter.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package i3c_vip_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam string I3C_VIP_VERSION = "1.0.0";

  `include "i3c_types.svh"
  `include "i3c_timing.svh"
  `include "i3c_config.svh"
  `include "i3c_items.svh"
  `include "i3c_bit_sampler.svh"
  `include "i3c_target_model.svh"
  `include "i3c_controller_driver.svh"
  `include "i3c_target_driver.svh"
  `include "i3c_checker.svh"
  `include "i3c_monitor.svh"
  `include "i3c_scoreboard.svh"
  `include "i3c_coverage.svh"
  `include "i3c_agent.svh"
  `include "i3c_reg_adapter.svh"
  `include "i3c_seq_lib.svh"
endpackage
