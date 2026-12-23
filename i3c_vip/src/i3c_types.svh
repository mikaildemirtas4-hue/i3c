//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_types.svh
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Standard     : IEEE 1800-2017
// Description  : Common types, CCC code table and helper functions: parity,
//                reserved addresses and CCC payload lengths.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

localparam bit [6:0] I3C_BCAST_ADDR = 7'h7E;
localparam bit [6:0] I3C_HJ_ADDR = 7'h02;

typedef enum bit {
  I3C_WRITE = 1'b0,
  I3C_READ  = 1'b1
} i3c_dir_e;

typedef enum bit [3:0] {
  I3C_OP_PRIVATE,       // SDR private transfer, one or more segments
  I3C_OP_I2C,           // legacy I2C transfer, one or more segments
  I3C_OP_CCC_BCAST,     // broadcast CCC
  I3C_OP_CCC_DIRECT,    // direct CCC, one segment per target
  I3C_OP_ENTDAA,        // dynamic address assignment
  I3C_OP_HDR_EXIT,      // HDR exit pattern
  I3C_OP_TARGET_RESET,  // target reset pattern
  I3C_OP_BUS_CHECK      // START, 7'h7E/W, STOP (gives targets an arbitration slot)
} i3c_op_e;

typedef enum bit [2:0] {
  I3C_ST_OK,          // every address and data byte acknowledged
  I3C_ST_BCAST_NACK,  // 7'h7E/W not acknowledged (error type CE2)
  I3C_ST_ADDR_NACK,   // at least one segment address not acknowledged
  I3C_ST_DATA_NACK,   // I2C data byte not acknowledged
  I3C_ST_DAA_ERROR,   // address assignment did not complete
  I3C_ST_TIMEOUT      // clock stretch or arbitration retry limit
} i3c_status_e;

typedef enum bit [1:0] {
  I3C_REQ_IBI,
  I3C_REQ_HOT_JOIN
} i3c_req_kind_e;

// Kind of a decoded bus segment (monitor output)
typedef enum bit [3:0] {
  I3C_SEG_BCAST,        // 7'h7E/W without a CCC
  I3C_SEG_CCC,          // 7'h7E/W + CCC code (and broadcast payload)
  I3C_SEG_CCC_DIRECT,   // target segment of a direct CCC
  I3C_SEG_DAA,          // one ENTDAA round
  I3C_SEG_PRIVATE,      // I3C private read or write
  I3C_SEG_I2C,          // legacy I2C read or write
  I3C_SEG_IBI,          // in-band interrupt
  I3C_SEG_HOT_JOIN,     // hot-join request
  I3C_SEG_HDR_EXIT,     // HDR exit pattern
  I3C_SEG_TARGET_RESET  // target reset pattern
} i3c_seg_kind_e;

typedef enum bit [1:0] {
  I3C_EV_BIT,
  I3C_EV_START,
  I3C_EV_STOP,
  I3C_EV_RESET
} i3c_event_e;
typedef enum bit [1:0] {
  I3C_PH_OD,
  I3C_PH_PP,
  I3C_PH_I2C,
  I3C_PH_IDLE
} i3c_phase_e;
typedef enum bit [1:0] {
  I3C_I2C_FM,
  I3C_I2C_FMP
} i3c_i2c_speed_e;

typedef bit [7:0] i3c_byte_q[$];

typedef enum bit [7:0] {
  CCC_ENEC_B     = 8'h00,
  CCC_DISEC_B    = 8'h01,
  CCC_ENTAS0_B   = 8'h02,
  CCC_ENTAS1_B   = 8'h03,
  CCC_ENTAS2_B   = 8'h04,
  CCC_ENTAS3_B   = 8'h05,
  CCC_RSTDAA_B   = 8'h06,
  CCC_ENTDAA     = 8'h07,
  CCC_DEFTGTS    = 8'h08,
  CCC_SETMWL_B   = 8'h09,
  CCC_SETMRL_B   = 8'h0A,
  CCC_ENTTM      = 8'h0B,
  CCC_SETBUSCON  = 8'h0C,
  CCC_ENDXFER_B  = 8'h12,
  CCC_ENTHDR0    = 8'h20,
  CCC_ENTHDR1    = 8'h21,
  CCC_ENTHDR2    = 8'h22,
  CCC_ENTHDR3    = 8'h23,
  CCC_ENTHDR4    = 8'h24,
  CCC_ENTHDR5    = 8'h25,
  CCC_ENTHDR6    = 8'h26,
  CCC_ENTHDR7    = 8'h27,
  CCC_SETXTIME_B = 8'h28,
  CCC_SETAASA    = 8'h29,
  CCC_RSTACT_B   = 8'h2A,
  CCC_DEFGRPA    = 8'h2B,
  CCC_RSTGRPA_B  = 8'h2C,
  CCC_MLANE_B    = 8'h2D,
  CCC_ENEC_D     = 8'h80,
  CCC_DISEC_D    = 8'h81,
  CCC_ENTAS0_D   = 8'h82,
  CCC_ENTAS1_D   = 8'h83,
  CCC_ENTAS2_D   = 8'h84,
  CCC_ENTAS3_D   = 8'h85,
  CCC_RSTDAA_D   = 8'h86,
  CCC_SETDASA    = 8'h87,
  CCC_SETNEWDA   = 8'h88,
  CCC_SETMWL_D   = 8'h89,
  CCC_SETMRL_D   = 8'h8A,
  CCC_GETMWL     = 8'h8B,
  CCC_GETMRL     = 8'h8C,
  CCC_GETPID     = 8'h8D,
  CCC_GETBCR     = 8'h8E,
  CCC_GETDCR     = 8'h8F,
  CCC_GETSTATUS  = 8'h90,
  CCC_GETACCCR   = 8'h91,
  CCC_ENDXFER_D  = 8'h92,
  CCC_SETBRGTGT  = 8'h93,
  CCC_GETMXDS    = 8'h94,
  CCC_GETCAPS    = 8'h95,
  CCC_SETROUTE   = 8'h96,
  CCC_SETXTIME_D = 8'h98,
  CCC_GETXTIME   = 8'h99,
  CCC_RSTACT_D   = 8'h9A,
  CCC_SETGRPA    = 8'h9B,
  CCC_RSTGRPA_D  = 8'h9C,
  CCC_MLANE_D    = 8'h9D
} i3c_ccc_e;

// ENEC/DISEC event bits
localparam int I3C_EVB_INT = 0;
localparam int I3C_EVB_CR = 1;
localparam int I3C_EVB_HJ = 3;

function automatic bit i3c_odd_parity(bit [7:0] d);
  return ~(^d);
endfunction

function automatic bit i3c_ccc_is_direct(bit [7:0] c);
  return c[7];
endfunction

function automatic bit i3c_ccc_is_enthdr(bit [7:0] c);
  return c inside {[8'h20 : 8'h27]};
endfunction

// 1 when target segments of this direct CCC must be reads, 0 when writes,
// 2 when both directions are legal, 3 when the code is not in the table
function automatic int i3c_ccc_direction(bit [7:0] c);
  case (c)
    CCC_GETMWL, CCC_GETMRL, CCC_GETPID, CCC_GETBCR, CCC_GETDCR, CCC_GETSTATUS,
    CCC_GETACCCR, CCC_GETMXDS, CCC_GETCAPS, CCC_GETXTIME:
    return 1;
    CCC_ENEC_D, CCC_DISEC_D, CCC_ENTAS0_D, CCC_ENTAS1_D, CCC_ENTAS2_D,
    CCC_ENTAS3_D, CCC_RSTDAA_D, CCC_SETDASA, CCC_SETNEWDA, CCC_SETMWL_D,
    CCC_SETMRL_D, CCC_SETBRGTGT, CCC_SETROUTE, CCC_SETXTIME_D, CCC_SETGRPA,
    CCC_RSTGRPA_D:
    return 0;
    CCC_RSTACT_D, CCC_ENDXFER_D, CCC_MLANE_D: return 2;
    default: return 3;
  endcase
endfunction

// Legal payload length of a CCC (per segment). Returns 0 if not constrained.
function automatic bit i3c_ccc_length(bit [7:0] c, output int lo, output int hi);
  lo = 0;
  hi = 0;
  case (c)
    CCC_ENEC_B, CCC_DISEC_B, CCC_ENEC_D, CCC_DISEC_D,
    CCC_SETDASA, CCC_SETNEWDA, CCC_GETBCR, CCC_GETDCR: begin
      lo = 1;
      hi = 1;
    end
    CCC_RSTDAA_B, CCC_SETAASA, CCC_ENTAS0_B, CCC_ENTAS1_B, CCC_ENTAS2_B,
    CCC_ENTAS3_B, CCC_ENTAS0_D, CCC_ENTAS1_D, CCC_ENTAS2_D,
    CCC_ENTAS3_D:                                      begin
      lo = 0;
      hi = 0;
    end
    CCC_SETMWL_B, CCC_SETMWL_D, CCC_GETMWL: begin
      lo = 2;
      hi = 2;
    end
    CCC_SETMRL_B, CCC_SETMRL_D, CCC_GETMRL: begin
      lo = 2;
      hi = 3;
    end
    CCC_GETPID: begin
      lo = 6;
      hi = 6;
    end
    CCC_GETSTATUS: begin
      lo = 2;
      hi = 2;
    end
    CCC_GETMXDS: begin
      lo = 2;
      hi = 5;
    end
    CCC_GETCAPS: begin
      lo = 1;
      hi = 4;
    end
    CCC_RSTACT_B: begin
      lo = 1;
      hi = 1;
    end
    default: return 0;
  endcase
  return 1;
endfunction

// Addresses that must never be assigned as a dynamic address: reserved by I2C
// and I3C, and all single-bit errors of 7'h7E
function automatic bit i3c_addr_is_reserved(bit [6:0] a);
  return (a <= 7'h07) || (a >= 7'h78) || (a inside {7'h3E, 7'h5E, 7'h6E, 7'h76});
endfunction

// Error type TE0: a single-bit error of 7'h7E/W, or 7'h7E/R outside ENTDAA
function automatic bit i3c_is_te0_header(bit [6:0] a, bit rnw);
  if (a == I3C_BCAST_ADDR) return rnw;
  return !rnw && (a inside {7'h3E, 7'h5E, 7'h6E, 7'h76, 7'h7A, 7'h7C, 7'h7F});
endfunction

function automatic string i3c_q2s(const ref i3c_byte_q q);
  string s = "";
  foreach (q[i]) s = {s, (i == 0) ? "" : " ", $sformatf("%02h", q[i])};
  return s;
endfunction
