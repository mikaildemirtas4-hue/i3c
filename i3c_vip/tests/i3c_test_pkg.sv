//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_test_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Package of the VIP self-test.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package i3c_test_pkg;
  timeunit 1ns; timeprecision 1ps;
  import uvm_pkg::*;
  import i3c_vip_pkg::*;
  `include "uvm_macros.svh"

  // Served by the bench
  bit reset_request = 0;
  bit inject_unknown = 0;  // X on SDA, seen by the monitor only

  `include "i3c_base_test.svh"
  `include "i3c_transfer_tests.svh"
  `include "i3c_ccc_tests.svh"
  `include "i3c_event_tests.svh"
  `include "i3c_error_tests.svh"
  `include "i3c_checker_tests.svh"
  `include "i3c_system_tests.svh"
endpackage
