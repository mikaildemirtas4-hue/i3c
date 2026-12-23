--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_hostbus.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Tests of the AXI4-Lite and APB interfaces on their own:
--                back-to-back and overlapping requests, late responses, byte
--                strobes and an APB bus with several slaves.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;
use work.tb_pkg.all;

entity tb_hostbus is
end entity tb_hostbus;

architecture sim of tb_hostbus is
  constant T_CLK   : time    := 10 ns;
  constant N       : natural := 2;                  -- 0 = target, 1 = controller
  constant R_IDCODE : byte_t := x"00";
  constant R_CTRL   : byte_t := x"08";
  constant R_IEN    : byte_t := x"14";
  constant R_BAD    : byte_t := x"FC";

  subtype word_t is std_logic_vector(31 downto 0);
  type word_a is array (0 to N-1) of word_t;
  type resp_a is array (0 to N-1) of std_logic_vector(1 downto 0);
  subtype sel_t is std_logic_vector(0 to N-1);

  shared variable sb_v : score_t;
  signal clk, rst_n : std_logic := '0';
  signal stop_sim   : boolean := false;

  -- AXI4-Lite: address and data are shared, the handshake signals are not
  signal awaddr, araddr   : byte_t := x"00";
  signal wdata            : word_t := (others => '0');
  signal wstrb            : std_logic_vector(3 downto 0) := "1111";
  signal awvalid, wvalid  : sel_t := (others => '0');
  signal bready           : sel_t := (others => '0');
  signal arvalid, rready  : sel_t := (others => '0');
  signal awready, wready  : sel_t;
  signal bvalid           : sel_t;
  signal arready, rvalid  : sel_t;
  signal bresp, rresp     : resp_a;
  signal rdata            : word_a;

  -- APB: one bus with two slaves
  signal paddr            : byte_t := x"00";
  signal pwdata           : word_t := (others => '0');
  signal psel             : sel_t := (others => '0');
  signal penable, pwrite  : std_logic := '0';
  signal pready, pslverr  : sel_t;
  signal prdata           : word_a;

  -- FIFO on its own, four entries
  signal f_flush, f_wr, f_rd    : std_logic := '0';
  signal f_din, f_dout          : byte_t := x"00";
  signal f_empty, f_full        : std_logic;
  signal f_level                : std_logic_vector(2 downto 0);
begin

  clk <= not clk after T_CLK/2 when not stop_sim;

  u_target_axil : entity work.i3c_target_axil
    generic map (
      G_CLK_KHZ => 100000
    )
    port map (
      clk_i         => clk,
      rst_n_i       => rst_n,
      s_axi_awaddr  => awaddr,
      s_axi_awvalid => awvalid(0),
      s_axi_awready => awready(0),
      s_axi_wdata   => wdata,
      s_axi_wstrb   => wstrb,
      s_axi_wvalid  => wvalid(0),
      s_axi_wready  => wready(0),
      s_axi_bresp   => bresp(0),
      s_axi_bvalid  => bvalid(0),
      s_axi_bready  => bready(0),
      s_axi_araddr  => araddr,
      s_axi_arvalid => arvalid(0),
      s_axi_arready => arready(0),
      s_axi_rdata   => rdata(0),
      s_axi_rresp   => rresp(0),
      s_axi_rvalid  => rvalid(0),
      s_axi_rready  => rready(0),
      irq_o         => open,
      rst_periph_o  => open,
      rst_chip_o    => open,
      scl_i         => '1',
      sda_i         => '1',
      sda_o         => open,
      sda_oe        => open
    );

  u_controller_axil : entity work.i3c_controller_axil
    generic map (
      G_CLK_KHZ => 100000
    )
    port map (
      clk_i         => clk,
      rst_n_i       => rst_n,
      s_axi_awaddr  => awaddr,
      s_axi_awvalid => awvalid(1),
      s_axi_awready => awready(1),
      s_axi_wdata   => wdata,
      s_axi_wstrb   => wstrb,
      s_axi_wvalid  => wvalid(1),
      s_axi_wready  => wready(1),
      s_axi_bresp   => bresp(1),
      s_axi_bvalid  => bvalid(1),
      s_axi_bready  => bready(1),
      s_axi_araddr  => araddr,
      s_axi_arvalid => arvalid(1),
      s_axi_arready => arready(1),
      s_axi_rdata   => rdata(1),
      s_axi_rresp   => rresp(1),
      s_axi_rvalid  => rvalid(1),
      s_axi_rready  => rready(1),
      irq_o         => open,
      scl_i         => '1',
      scl_o         => open,
      scl_oe        => open,
      sda_i         => '1',
      sda_o         => open,
      sda_oe        => open
    );

  u_target_apb : entity work.i3c_target_apb
    generic map (
      G_CLK_KHZ => 100000
    )
    port map (
      clk_i        => clk,
      rst_n_i      => rst_n,
      paddr        => paddr,
      psel         => psel(0),
      penable      => penable,
      pwrite       => pwrite,
      pwdata       => pwdata,
      pready       => pready(0),
      prdata       => prdata(0),
      pslverr      => pslverr(0),
      irq_o        => open,
      rst_periph_o => open,
      rst_chip_o   => open,
      scl_i        => '1',
      sda_i        => '1',
      sda_o        => open,
      sda_oe       => open
    );

  u_controller_apb : entity work.i3c_controller_apb
    generic map (
      G_CLK_KHZ => 100000
    )
    port map (
      clk_i   => clk,
      rst_n_i => rst_n,
      paddr   => paddr,
      psel    => psel(1),
      penable => penable,
      pwrite  => pwrite,
      pwdata  => pwdata,
      pready  => pready(1),
      prdata  => prdata(1),
      pslverr => pslverr(1),
      irq_o   => open,
      scl_i   => '1',
      scl_o   => open,
      scl_oe  => open,
      sda_i   => '1',
      sda_o   => open,
      sda_oe  => open
    );

  u_fifo : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 8,
      G_DEPTH_LOG2 => 2
    )
    port map (
      clk_i   => clk,
      rst_n_i => rst_n,
      flush_i => f_flush,
      wr_i    => f_wr,
      data_i  => f_din,
      rd_i    => f_rd,
      data_o  => f_dout,
      empty_o => f_empty,
      full_o  => f_full,
      level_o => f_level
    );

  p_test : process
    variable d : word_t;
    variable e : std_logic;

    function w(v : natural) return word_t is
    begin
      return std_logic_vector(to_unsigned(v, 32));
    end function;

    -- Inputs change just after the rising edge
    procedure tick(cycles : positive := 1) is
    begin
      for i in 1 to cycles loop
        wait until rising_edge(clk);
      end loop;
      wait for 1 ns;
    end procedure;

    procedure axi_wr(i : natural; a : byte_t; v : word_t;
      s : std_logic_vector(3 downto 0) := "1111") is
    begin
      awaddr <= a;
      wdata  <= v;
      wstrb  <= s;
      awvalid(i) <= '1';
      wvalid(i)  <= '1';
      bready(i)  <= '1';
      wait until rising_edge(clk) and awready(i) = '1' and wready(i) = '1';
      wait for 1 ns;
      awvalid(i) <= '0';
      wvalid(i)  <= '0';
      wait until rising_edge(clk) and bvalid(i) = '1';
      e := bresp(i)(1);
      wait for 1 ns;
      bready(i) <= '0';
    end procedure;

    procedure axi_rd(i : natural; a : byte_t) is
    begin
      araddr <= a;
      arvalid(i) <= '1';
      rready(i)  <= '1';
      wait until rising_edge(clk) and arready(i) = '1';
      wait for 1 ns;
      arvalid(i) <= '0';
      wait until rising_edge(clk) and rvalid(i) = '1';
      d := rdata(i);
      e := rresp(i)(1);
      wait for 1 ns;
      rready(i) <= '0';
    end procedure;

    procedure apb(s : sel_t; a : byte_t; wr : std_logic; v : word_t := (others => '0')) is
    begin
      paddr  <= a;
      pwdata <= v;
      pwrite <= wr;
      psel   <= s;
      tick;
      penable <= '1';
      wait for 1 ns;
      for i in s'range loop
        if s(i) = '1' then
          d := prdata(i);
          e := pslverr(i);
        else
          sb_v.chk(pslverr(i) = '0', "301", "no error from the slave that is not selected");
        end if;
      end loop;
      tick;
      penable <= '0';
      psel    <= (others => '0');
    end procedure;

    -- One clock with the given strobes, then the expected level and front byte
    procedure fifo(wr : std_logic; rd : std_logic; v : natural; level : natural; front : natural;
      r : string; what : string) is
    begin
      f_wr  <= wr;
      f_rd  <= rd;
      f_din <= sl(v, 8);
      tick;
      f_wr <= '0';
      f_rd <= '0';
      sb_v.chk(unsigned(f_level) = level and (level = 0 or f_dout = sl(front, 8))
        and f_empty = to_sl(level = 0) and f_full = to_sl(level = 4), r, what);
    end procedure;

    variable strb : std_logic_vector(3 downto 0);
    variable sel  : sel_t;
  begin
    tick(5);
    rst_n <= '1';
    tick(10);

    for i in 0 to N-1 loop
      sb_v.tc("TC_H01_axi_strobes");
      axi_wr(i, R_IEN, w(16#2A#));
      for s in 0 to 15 loop
        strb := sl(s, 4);
        axi_wr(i, R_IEN, w(16#15#), strb);
        if s = 15 then
          sb_v.chk(e = '0', "300", "full write accepted");
        else
          sb_v.chk(e = '1', "303", "partial write refused, strobes " & hx(strb));
        end if;
        axi_rd(i, R_IEN);
        if s = 15 then
          sb_v.chk(d = w(16#15#), "300", "full write stored");
        else
          sb_v.chk(d = w(16#2A#), "303", "partial write has no effect, strobes " & hx(strb));
        end if;
      end loop;

      sb_v.tc("TC_H02_axi_write_waits");
      awaddr <= R_IEN;
      wdata  <= w(16#01#);
      wstrb  <= "1111";
      awvalid(i) <= '1';
      tick(3);
      sb_v.chk(awready(i) = '0' and bvalid(i) = '0', "300", "address alone is not taken");
      wvalid(i) <= '1';
      tick;
      -- The first response is not taken yet; the next request is already there
      wdata <= w(16#02#);
      wait for 1 ns;
      for k in 0 to 3 loop
        sb_v.chk(awready(i) = '0' and wready(i) = '0' and bvalid(i) = '1', "300",
          "next write waits while a response is pending");
        tick;
      end loop;
      axi_rd(i, R_IEN);
      sb_v.chk(d = w(16#01#) and bvalid(i) = '1', "300", "read passes a waiting write response");
      bready(i) <= '1';
      tick;
      sb_v.chk(awready(i) = '1' and bvalid(i) = '0', "300", "next write taken after the response");
      tick;
      awvalid(i) <= '0';
      wvalid(i)  <= '0';
      sb_v.chk(bvalid(i) = '1' and bresp(i) = "00", "300", "second response");
      tick;
      bready(i) <= '0';
      axi_rd(i, R_IEN);
      sb_v.chk(d = w(16#02#), "300", "both writes carried out in order");
      wvalid(i) <= '1';
      tick(3);
      sb_v.chk(wready(i) = '0' and bvalid(i) = '0', "300", "data alone is not taken");
      wvalid(i) <= '0';

      sb_v.tc("TC_H03_axi_read_waits");
      araddr <= R_IEN;
      arvalid(i) <= '1';
      tick;
      araddr <= R_BAD;
      wait for 1 ns;
      for k in 0 to 3 loop
        sb_v.chk(arready(i) = '0' and rvalid(i) = '1' and rdata(i) = w(16#02#)
          and rresp(i) = "00", "300", "read data stable until taken");
        tick;
      end loop;
      rready(i) <= '1';
      tick;
      sb_v.chk(arready(i) = '1' and rvalid(i) = '0', "300", "next read taken after the response");
      tick;
      arvalid(i) <= '0';
      sb_v.chk(rvalid(i) = '1' and rresp(i) = "10", "302", "read of an unmapped address refused");
      tick;
      rready(i) <= '0';

      sb_v.tc("TC_H04_axi_read_and_write");
      awaddr <= R_IEN;
      araddr <= R_IEN;
      wdata  <= w(16#07#);
      awvalid(i) <= '1';
      wvalid(i)  <= '1';
      arvalid(i) <= '1';
      wait for 1 ns;
      sb_v.chk(awready(i) = '1' and arready(i) = '0', "300", "write goes first");
      tick;
      awvalid(i) <= '0';
      wvalid(i)  <= '0';
      wait for 1 ns;
      sb_v.chk(arready(i) = '1' and bvalid(i) = '1', "300", "read follows one clock later");
      tick;
      arvalid(i) <= '0';
      sb_v.chk(rvalid(i) = '1' and rdata(i) = w(16#07#), "300", "read returns the new value");
      bready(i) <= '1';
      rready(i) <= '1';
      tick;
      bready(i) <= '0';
      rready(i) <= '0';
      sb_v.chk(bvalid(i) = '0' and rvalid(i) = '0', "300", "both responses taken together");
    end loop;

    sb_v.tc("TC_H10_apb_two_slaves");
    for i in 0 to N-1 loop
      sel    := (others => '0');
      sel(i) := '1';
      apb(sel, R_IEN, '1', w(16#10# + i));
      sb_v.chk(e = '0', "301", "write accepted");
    end loop;
    for i in 0 to N-1 loop
      sel    := (others => '0');
      sel(i) := '1';
      apb(sel, R_IEN, '0');
      sb_v.chk(d = w(16#10# + i) and e = '0', "301", "access reaches only the selected slave");
      apb(sel, R_IDCODE, '1');
      sb_v.chk(e = '1', "302", "write to a read-only register refused");
      apb(sel, R_BAD, '0');
      sb_v.chk(e = '1', "302", "read of an unmapped address refused");
      apb(sel, R_BAD, '1');
      sb_v.chk(e = '1', "302", "write to an unmapped address refused");
    end loop;
    -- Access to a third slave: enable without select, read and write
    apb("00", R_IEN, '1', w(16#7F#));
    apb("00", R_BAD, '0');
    -- Setup phase alone must not write
    paddr  <= R_IEN;
    pwdata <= w(16#7F#);
    pwrite <= '1';
    psel   <= "11";
    tick;
    psel   <= "00";
    pwrite <= '0';
    tick;
    for i in 0 to N-1 loop
      sel    := (others => '0');
      sel(i) := '1';
      apb(sel, R_IEN, '0');
      sb_v.chk(d = w(16#10# + i), "301", "no write without select and enable");
      sb_v.chk(pready(i) = '1', "301", "no wait states");
    end loop;

    sb_v.tc("TC_H20_fifo");
    fifo('0', '1', 0, 0, 0, "306", "read from an empty FIFO");
    fifo('1', '1', 1, 1, 1, "306", "write and read, empty: only the write counts");
    fifo('1', '1', 2, 1, 2, "305", "write and read, one entry");
    fifo('1', '0', 3, 2, 2, "305", "write");
    fifo('1', '1', 4, 2, 3, "305", "write and read, two entries");
    fifo('1', '0', 5, 3, 3, "305", "write");
    fifo('1', '0', 6, 4, 3, "305", "write, now full");
    fifo('1', '0', 7, 4, 3, "305", "write to a full FIFO dropped");
    fifo('1', '1', 8, 3, 4, "305", "write and read, full: only the read counts");
    fifo('0', '1', 0, 2, 5, "305", "read");
    fifo('0', '1', 0, 1, 6, "305", "read");
    fifo('0', '1', 0, 0, 0, "305", "last read");
    fifo('1', '0', 9, 1, 9, "305", "write");
    f_flush <= '1';
    fifo('1', '0', 10, 0, 0, "307", "flush wins over a write");
    f_flush <= '0';

    sb_v.summary("tb_hostbus");
    stop_sim <= true;
    wait;
  end process p_test;

end architecture sim;
