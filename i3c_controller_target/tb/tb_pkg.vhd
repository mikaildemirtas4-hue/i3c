--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_pkg.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Testbench package: scoreboard, log output, host bus types
--                and conversion functions.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

package tb_pkg is

  subtype byte_t is std_logic_vector(7 downto 0);
  type bytes_t is array (natural range <>) of byte_t;

  -- Checks and errors of the whole run
  type score_t is protected
    procedure tc(name : string);
    procedure chk(ok : boolean; req : string; what : string);
    procedure summary(name : string);
    impure function errors return natural;
  end protected score_t;

  type host_req_t is record
    addr  : byte_t;
    wdata : std_logic_vector(31 downto 0);
    strb  : std_logic_vector(3 downto 0);
    wr    : std_logic;
    rd    : std_logic;
  end record;
  constant HOST_IDLE : host_req_t := (x"00", x"00000000", "1111", '0', '0');
  type host_rsp_t is record
    rdata : std_logic_vector(31 downto 0);
    err   : std_logic;
    done  : std_logic;
  end record;

  function hx(v : std_logic_vector) return string;
  function sl(v : integer; n : positive) return std_logic_vector;

end package tb_pkg;

package body tb_pkg is

  type score_t is protected body
    variable tc_name : line;
    variable n_ok, n_bad : natural := 0;

    procedure tc(name : string) is
      variable l : line;
    begin
      if tc_name /= null then
        deallocate(tc_name);
      end if;
      tc_name := new string'(name);
      write(l, string'("TC;") & name & ";" & time'image(now));
      writeline(output, l);
    end procedure;

    procedure chk(ok : boolean; req : string; what : string) is
      variable l : line;
    begin
      if ok then
        n_ok := n_ok + 1;
        write(l, string'("CHK;I3C-CT-REQ-") & req & ";PASS;" & tc_name.all & ";" & what);
      else
        n_bad := n_bad + 1;
        write(l, string'("CHK;I3C-CT-REQ-") & req & ";FAIL;" & tc_name.all & ";" & what
                 & ";" & time'image(now));
      end if;
      writeline(output, l);
    end procedure;

    procedure summary(name : string) is
      variable l : line;
    begin
      write(l, string'("SUM;") & name & ";" & integer'image(n_ok) & ";" & integer'image(n_bad));
      writeline(output, l);
    end procedure;

    impure function errors return natural is
    begin
      return n_bad;
    end function;
  end protected body score_t;

  function hx(v : std_logic_vector) return string is
  begin
    return to_hstring(v);
  end function;

  function sl(v : integer; n : positive) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(v, n));
  end function;

end package body tb_pkg;
