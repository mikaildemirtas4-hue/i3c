--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_fifo.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-001, 006, 305-307
-- Description  : Synchronous first-word-fall-through FIFO with fill level
--                and flush. The storage maps to distributed RAM.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_fifo is
  generic (
    G_WIDTH      : positive := 8;
    G_DEPTH_LOG2 : integer range 1 to 12 := 4
  );
  port (
    clk_i   : in  std_logic;
    rst_n_i : in  std_logic;
    flush_i : in  std_logic;
    wr_i    : in  std_logic;                               -- ignored when full
    data_i  : in  std_logic_vector(G_WIDTH-1 downto 0);
    rd_i    : in  std_logic;                               -- ignored when empty
    data_o  : out std_logic_vector(G_WIDTH-1 downto 0);    -- valid while empty_o = '0'
    empty_o : out std_logic;
    full_o  : out std_logic;
    level_o : out std_logic_vector(G_DEPTH_LOG2 downto 0)
  );
end entity i3c_fifo;

architecture rtl of i3c_fifo is
  constant C_DEPTH : positive := 2**G_DEPTH_LOG2;
  type mem_t is array (0 to C_DEPTH-1) of std_logic_vector(G_WIDTH-1 downto 0);
  signal mem_q        : mem_t;
  signal wptr_q       : unsigned(G_DEPTH_LOG2-1 downto 0);
  signal rptr_q       : unsigned(G_DEPTH_LOG2-1 downto 0);
  signal level_q      : unsigned(G_DEPTH_LOG2 downto 0);
  signal empty, full  : std_logic;
  signal do_wr, do_rd : std_logic;
begin

  empty <= to_sl(level_q = 0);
  full  <= level_q(G_DEPTH_LOG2);
  do_wr <= wr_i and not full;
  do_rd <= rd_i and not empty;

  -- Storage without reset, so that it can map to distributed RAM. A location is
  -- never read before it has been written because empty_o guards the output.
  p_mem : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if do_wr = '1' then
        mem_q(to_integer(wptr_q)) <= data_i;
      end if;
    end if;
  end process p_mem;

  p_ctrl : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      wptr_q  <= (others => '0');
      rptr_q  <= (others => '0');
      level_q <= (others => '0');
    elsif rising_edge(clk_i) then
      if flush_i = '1' then
        wptr_q  <= (others => '0');
        rptr_q  <= (others => '0');
        level_q <= (others => '0');
      else
        if do_wr = '1' then
          wptr_q <= wptr_q + 1;
        end if;
        if do_rd = '1' then
          rptr_q <= rptr_q + 1;
        end if;
        if do_wr = '1' and do_rd = '0' then
          level_q <= level_q + 1;
        elsif do_wr = '0' and do_rd = '1' then
          level_q <= level_q - 1;
        end if;
      end if;
    end if;
  end process p_ctrl;

  data_o  <= mem_q(to_integer(rptr_q));
  empty_o <= empty;
  full_o  <= full;
  level_o <= std_logic_vector(level_q);

end architecture rtl;
