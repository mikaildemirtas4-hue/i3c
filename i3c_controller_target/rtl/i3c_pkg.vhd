--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_pkg.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-003, 126, 150, 308
-- Description  : Shared constants and functions: reserved addresses, Common
--                Command Codes, response codes, parity, address checks and
--                conversion of times to clock cycles.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package i3c_pkg is

  -- Identification, readable through the register interface
  constant C_CORE_ID_TARGET     : std_logic_vector(31 downto 0) := x"49334354"; -- "I3CT"
  constant C_CORE_ID_CONTROLLER : std_logic_vector(31 downto 0) := x"49334343"; -- "I3CC"
  constant C_CORE_VERSION       : std_logic_vector(31 downto 0) := x"00010000"; -- 1.0.0

  -- Reserved addresses
  constant C_ADDR_BCAST : std_logic_vector(6 downto 0) := "1111110"; -- 7'h7E
  constant C_ADDR_HJ    : std_logic_vector(6 downto 0) := "0000010"; -- 7'h02

  -- Common Command Codes, broadcast form
  constant C_CCC_ENEC_B    : std_logic_vector(7 downto 0) := x"00";
  constant C_CCC_DISEC_B   : std_logic_vector(7 downto 0) := x"01";
  constant C_CCC_ENTAS0_B  : std_logic_vector(7 downto 0) := x"02";
  constant C_CCC_ENTAS1_B  : std_logic_vector(7 downto 0) := x"03";
  constant C_CCC_ENTAS2_B  : std_logic_vector(7 downto 0) := x"04";
  constant C_CCC_ENTAS3_B  : std_logic_vector(7 downto 0) := x"05";
  constant C_CCC_RSTDAA_B  : std_logic_vector(7 downto 0) := x"06";
  constant C_CCC_ENTDAA_B  : std_logic_vector(7 downto 0) := x"07";
  constant C_CCC_SETMWL_B  : std_logic_vector(7 downto 0) := x"09";
  constant C_CCC_SETMRL_B  : std_logic_vector(7 downto 0) := x"0A";
  constant C_CCC_SETAASA_B : std_logic_vector(7 downto 0) := x"29";
  constant C_CCC_RSTACT_B  : std_logic_vector(7 downto 0) := x"2A";
  -- Common Command Codes, direct form
  constant C_CCC_ENEC_D    : std_logic_vector(7 downto 0) := x"80";
  constant C_CCC_DISEC_D   : std_logic_vector(7 downto 0) := x"81";
  constant C_CCC_ENTAS0_D  : std_logic_vector(7 downto 0) := x"82";
  constant C_CCC_ENTAS1_D  : std_logic_vector(7 downto 0) := x"83";
  constant C_CCC_ENTAS2_D  : std_logic_vector(7 downto 0) := x"84";
  constant C_CCC_ENTAS3_D  : std_logic_vector(7 downto 0) := x"85";
  constant C_CCC_SETDASA_D : std_logic_vector(7 downto 0) := x"87";
  constant C_CCC_SETNEWDA_D: std_logic_vector(7 downto 0) := x"88";
  constant C_CCC_SETMWL_D  : std_logic_vector(7 downto 0) := x"89";
  constant C_CCC_SETMRL_D  : std_logic_vector(7 downto 0) := x"8A";
  constant C_CCC_GETMWL_D  : std_logic_vector(7 downto 0) := x"8B";
  constant C_CCC_GETMRL_D  : std_logic_vector(7 downto 0) := x"8C";
  constant C_CCC_GETPID_D  : std_logic_vector(7 downto 0) := x"8D";
  constant C_CCC_GETBCR_D  : std_logic_vector(7 downto 0) := x"8E";
  constant C_CCC_GETDCR_D  : std_logic_vector(7 downto 0) := x"8F";
  constant C_CCC_GETSTAT_D : std_logic_vector(7 downto 0) := x"90";
  constant C_CCC_GETMXDS_D : std_logic_vector(7 downto 0) := x"94";
  constant C_CCC_GETCAPS_D : std_logic_vector(7 downto 0) := x"95";
  constant C_CCC_RSTACT_D  : std_logic_vector(7 downto 0) := x"9A";

  -- Controller response status codes
  constant C_RSP_OK        : std_logic_vector(3 downto 0) := x"0";
  constant C_RSP_NO_BCAST  : std_logic_vector(3 downto 0) := x"1"; -- CE2: 7'h7E not acknowledged
  constant C_RSP_NACK_ADDR : std_logic_vector(3 downto 0) := x"2";
  constant C_RSP_NACK_DATA : std_logic_vector(3 downto 0) := x"3"; -- legacy I2C write only
  constant C_RSP_STALL     : std_logic_vector(3 downto 0) := x"4"; -- host starved the stream
  constant C_RSP_BAD_CMD   : std_logic_vector(3 downto 0) := x"5";
  constant C_RSP_SHORT     : std_logic_vector(3 downto 0) := x"6"; -- target ended the read early
  constant C_RSP_DAA_FAIL  : std_logic_vector(3 downto 0) := x"7";

  -- Controller command operation codes
  constant C_OP_XFER     : std_logic_vector(1 downto 0) := "00";
  constant C_OP_DAA      : std_logic_vector(1 downto 0) := "01";
  constant C_OP_HDR_EXIT : std_logic_vector(1 downto 0) := "10";
  constant C_OP_TGT_RST  : std_logic_vector(1 downto 0) := "11";

  -- XOR reduction of a vector
  function xor_red(v : std_logic_vector) return std_logic;
  -- I3C odd parity of a data byte or address (T bit of write data, PAR of ENTDAA)
  function odd_par(v : std_logic_vector) return std_logic;
  -- '1' when an address is allowed as a dynamic address
  function is_valid_da(a : std_logic_vector(6 downto 0)) return std_logic;
  -- '1' when a header differs from 7'h7E/W by exactly one bit (error type TE0)
  function is_te0(h : std_logic_vector(7 downto 0)) return std_logic;
  -- Smallest number of clock cycles that lasts at least ns nanoseconds
  function cyc(khz : positive; ns : natural) return positive;
  -- Boolean to std_logic
  function to_sl(b : boolean) return std_logic;
  -- Larger of two integers
  function max2(a : integer; b : integer) return integer;

end package i3c_pkg;

package body i3c_pkg is

  function xor_red(v : std_logic_vector) return std_logic is
    variable r : std_logic;
  begin
    r := '0';
    for i in v'range loop
      r := r xor v(i);
    end loop;
    return r;
  end function xor_red;

  function odd_par(v : std_logic_vector) return std_logic is
  begin
    return not xor_red(v);
  end function odd_par;

  function to_sl(b : boolean) return std_logic is
  begin
    if b then
      return '1';
    else
      return '0';
    end if;
  end function to_sl;

  function max2(a : integer; b : integer) return integer is
  begin
    if a > b then
      return a;
    else
      return b;
    end if;
  end function max2;

  function is_te0(h : std_logic_vector(7 downto 0)) return std_logic is
    variable d : std_logic_vector(7 downto 0);
    variable n : natural range 0 to 8;
  begin
    d := h xor (C_ADDR_BCAST & '0');
    n := 0;
    for i in d'range loop
      if d(i) = '1' then
        n := n + 1;
      end if;
    end loop;
    return to_sl(n = 1);
  end function is_te0;

  function is_valid_da(a : std_logic_vector(6 downto 0)) return std_logic is
    variable bad : boolean;
  begin
    bad := (a = "0000000") or (a = "0000001") or (a = C_ADDR_HJ) or (a = C_ADDR_BCAST)
           or (is_te0(a & '0') = '1');
    return to_sl(not bad);
  end function is_valid_da;

  -- The split keeps every intermediate value inside the 32-bit integer range
  -- for clocks up to 1 GHz and times up to 1 ms.
  function cyc(khz : positive; ns : natural) return positive is
    variable us_part : natural;
    variable ns_part : natural;
    variable r       : natural;
  begin
    us_part := ((khz + 999) / 1000) * (ns / 1000);
    ns_part := (((khz + 999) / 1000) * (ns mod 1000) + 999) / 1000;
    r       := us_part + ns_part;
    if r = 0 then
      r := 1;
    end if;
    return r;
  end function cyc;

end package body i3c_pkg;
