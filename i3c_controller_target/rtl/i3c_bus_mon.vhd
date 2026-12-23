--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_bus_mon.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-004, 008, 009, 140, 145, 157-160
-- Description  : Bus monitor of the target. Synchronizes SCL and SDA,
--                applies the optional I2C spike filter and detects bus
--                edges, START, STOP, the HDR Exit Pattern, the Target Reset
--                Pattern and the idle and stall times.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use work.i3c_pkg.all;

entity i3c_bus_mon is
  generic (
    G_CLK_KHZ     : positive := 200000;
    G_SYNC_STAGES : integer range 2 to 4 := 2;
    G_FILTER_NS   : natural  := 50       -- 0 removes the I2C spike filter
  );
  port (
    clk_i       : in  std_logic;
    rst_n_i     : in  std_logic;
    scl_i       : in  std_logic;         -- raw pad level
    sda_i       : in  std_logic;         -- raw pad level
    filt_en_i   : in  std_logic;         -- '1' keeps the spike filter in the path
    scl_o       : out std_logic;
    sda_o       : out std_logic;
    scl_rise_o  : out std_logic;
    scl_fall_o  : out std_logic;
    start_o     : out std_logic;         -- START or repeated START
    stop_o      : out std_logic;
    exit_o      : out std_logic;         -- HDR Exit Pattern: fourth SDA fall with SCL low
    trst_o      : out std_logic;         -- complete Target Reset Pattern
    avail_o     : out std_logic;         -- both lines high for tAVAL (1 us)
    quiet60_o   : out std_logic;         -- both lines high for 60 us
    idle_o      : out std_logic;         -- both lines high for tIDLE (200 us)
    stall_o     : out std_logic          -- SCL unchanged for 100 us
  );
end entity i3c_bus_mon;

architecture rtl of i3c_bus_mon is

  constant C_AVAL  : positive := cyc(G_CLK_KHZ, 1000);
  constant C_Q60   : positive := cyc(G_CLK_KHZ, 60000);
  constant C_IDLE  : positive := cyc(G_CLK_KHZ, 200000);
  constant C_STALL : positive := cyc(G_CLK_KHZ, 100000);
  constant C_FILT  : positive := cyc(G_CLK_KHZ, G_FILTER_NS);

  signal scl_meta_q, sda_meta_q : std_logic_vector(G_SYNC_STAGES-1 downto 0);
  signal scl_raw, sda_raw       : std_logic;
  signal scl_flt_q, sda_flt_q   : std_logic;
  signal filt_act_q             : std_logic;
  signal scl, sda               : std_logic;
  signal scl_d_q, sda_d_q       : std_logic;
  signal start, stop            : std_logic;
  signal scl_rise, scl_fall     : std_logic;
  signal sda_rise, sda_fall     : std_logic;
  signal high_cnt_q             : integer range 0 to C_IDLE;
  signal stall_cnt_q            : integer range 0 to C_STALL;
  signal fall_cnt_q             : integer range 0 to 4;
  signal edge_cnt_q             : integer range 0 to 14;
  signal trst_arm_q, trst_sr_q  : std_logic;
  signal scl_r_q, sda_r_q       : std_logic;

  attribute async_reg : string;
  attribute async_reg of scl_meta_q : signal is "true";
  attribute async_reg of sda_meta_q : signal is "true";

begin

  -- Metastability protection -------------------------------------------------
  p_sync : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      scl_meta_q <= (others => '1');
      sda_meta_q <= (others => '1');
    elsif rising_edge(clk_i) then
      scl_meta_q <= scl_meta_q(G_SYNC_STAGES-2 downto 0) & to_x01(scl_i);
      sda_meta_q <= sda_meta_q(G_SYNC_STAGES-2 downto 0) & to_x01(sda_i);
    end if;
  end process p_sync;

  scl_raw <= scl_meta_q(G_SYNC_STAGES-1);
  sda_raw <= sda_meta_q(G_SYNC_STAGES-1);

  -- Spike filter for legacy I2C operation ------------------------------------
  g_filter : if G_FILTER_NS > 0 generate
    signal scl_cnt_q, sda_cnt_q : integer range 0 to C_FILT;
  begin
    p_filter : process (clk_i, rst_n_i)
    begin
      if rst_n_i = '0' then
        scl_flt_q  <= '1';
        sda_flt_q  <= '1';
        scl_cnt_q  <= 0;
        sda_cnt_q  <= 0;
        filt_act_q <= '1';
      elsif rising_edge(clk_i) then
        if scl_raw = scl_flt_q then
          scl_cnt_q <= 0;
        elsif scl_cnt_q = C_FILT then
          scl_cnt_q <= 0;
          scl_flt_q <= scl_raw;
        else
          scl_cnt_q <= scl_cnt_q + 1;
        end if;
        if sda_raw = sda_flt_q then
          sda_cnt_q <= 0;
        elsif sda_cnt_q = C_FILT then
          sda_cnt_q <= 0;
          sda_flt_q <= sda_raw;
        else
          sda_cnt_q <= sda_cnt_q + 1;
        end if;
        -- The path is switched only while both versions agree, so that the
        -- switch itself can never look like a bus edge.
        if scl_raw = scl_flt_q and sda_raw = sda_flt_q then
          filt_act_q <= filt_en_i;
        end if;
      end if;
    end process p_filter;
  end generate g_filter;

  g_no_filter : if G_FILTER_NS = 0 generate
    scl_flt_q  <= '1';
    sda_flt_q  <= '1';
    filt_act_q <= '0';
  end generate g_no_filter;

  scl <= scl_flt_q when filt_act_q = '1' else scl_raw;
  sda <= sda_flt_q when filt_act_q = '1' else sda_raw;

  -- Edge and condition detection ---------------------------------------------
  p_edge : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      scl_d_q <= '1';
      sda_d_q <= '1';
    elsif rising_edge(clk_i) then
      scl_d_q <= scl;
      sda_d_q <= sda;
    end if;
  end process p_edge;

  scl_rise <= scl and not scl_d_q;
  scl_fall <= scl_d_q and not scl;
  sda_rise <= sda and not sda_d_q;
  sda_fall <= sda_d_q and not sda;
  start    <= sda_fall and scl and scl_d_q;
  stop     <= sda_rise and scl and scl_d_q;

  -- Bus condition timers ------------------------------------------------------
  p_timers : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      high_cnt_q  <= 0;
      stall_cnt_q <= 0;
      avail_o     <= '0';
      quiet60_o   <= '0';
      idle_o      <= '0';
      stall_o     <= '0';
    elsif rising_edge(clk_i) then
      -- The flags are registered: they rise one clock after the count and fall with it
      avail_o   <= scl and sda and to_sl(high_cnt_q >= C_AVAL);
      quiet60_o <= scl and sda and to_sl(high_cnt_q >= C_Q60);
      idle_o    <= scl and sda and to_sl(high_cnt_q = C_IDLE);
      stall_o   <= to_sl(stall_cnt_q = C_STALL) and not (scl_rise or scl_fall);
      if scl = '0' or sda = '0' then
        high_cnt_q <= 0;
      elsif high_cnt_q /= C_IDLE then
        high_cnt_q <= high_cnt_q + 1;
      end if;
      if scl_rise = '1' or scl_fall = '1' then
        stall_cnt_q <= 0;
      elsif stall_cnt_q /= C_STALL then
        stall_cnt_q <= stall_cnt_q + 1;
      end if;
    end if;
  end process p_timers;

  -- HDR Exit Pattern and Target Reset Pattern ---------------------------------
  -- Both are recognized on the unfiltered lines: a controller may send them at
  -- full speed to a target that still has its spike filter switched on.
  p_pattern : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      scl_r_q    <= '1';
      sda_r_q    <= '1';
      fall_cnt_q <= 0;
      edge_cnt_q <= 0;
      trst_arm_q <= '0';
      trst_sr_q  <= '0';
      exit_o     <= '0';
      trst_o     <= '0';
    elsif rising_edge(clk_i) then
      scl_r_q <= scl_raw;
      sda_r_q <= sda_raw;
      exit_o  <= '0';
      trst_o  <= '0';
      if scl_raw = '1' then
        fall_cnt_q <= 0;
        edge_cnt_q <= 0;
      elsif scl_r_q = '0' and sda_raw /= sda_r_q then
        if sda_raw = '0' and fall_cnt_q /= 4 then
          fall_cnt_q <= fall_cnt_q + 1;
          exit_o     <= to_sl(fall_cnt_q = 3);
        end if;
        if edge_cnt_q /= 14 then
          edge_cnt_q <= edge_cnt_q + 1;
        end if;
      end if;
      -- Reset pattern: 14 SDA edges, SCL rise, repeated START, STOP
      if scl_raw = '0' then
        trst_arm_q <= '0';
        trst_sr_q  <= '0';
      elsif scl_r_q = '0' then
        trst_arm_q <= to_sl(edge_cnt_q = 14);
      elsif sda_raw = '0' and sda_r_q = '1' then
        trst_sr_q  <= trst_arm_q;
      elsif sda_raw = '1' and sda_r_q = '0' then
        trst_o     <= trst_sr_q;
        trst_arm_q <= '0';
        trst_sr_q  <= '0';
      end if;
    end if;
  end process p_pattern;

  scl_o      <= scl;
  sda_o      <= sda;
  scl_rise_o <= scl_rise;
  scl_fall_o <= scl_fall;
  start_o    <= start;
  stop_o     <= stop;

end architecture rtl;
