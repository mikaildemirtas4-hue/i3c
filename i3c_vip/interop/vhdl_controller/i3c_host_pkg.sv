//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_host_pkg.sv
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017, UVM (IEEE 1800.2)
// Description  : Command type and host-side queues of the controller bench.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

package i3c_host_pkg;
  typedef struct packed {
    logic [1:0]  op;      // 0 transfer, 1 ENTDAA, 2 HDR exit, 3 target reset
    logic [6:0]  addr;
    logic        rnw;
    logic        i2c;
    logic        hdr7e;
    logic        stop;
    logic        ccc_en;
    logic [7:0]  ccc;
    logic        db_en;
    logic [7:0]  db;
    logic [15:0] len;
  } i3c_host_cmd_t;

  // Kept in an object, not in the interface: tools handle virtual interface
  // members of queue type poorly
  class i3c_host_data;
    // Host-side queues
    bit [ 7:0] wr_q    [$];  // data to send
    bit [ 7:0] rd_q    [$];  // data received by the present command
    bit [ 6:0] daa_pool[$];  // addresses to assign
    bit [63:0] daa_ids [$];  // identities received
    bit [ 6:0] daa_das [$];
    bit [ 9:0] ibi_q   [$];  // {last, header, byte}
  endclass
endpackage
