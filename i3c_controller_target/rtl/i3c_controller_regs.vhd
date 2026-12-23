--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_controller_regs.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-006, 200, 211, 213, 217, 219, 300-302, 304-309
-- Description  : Register file, FIFOs, dynamic address supply, IBI accept
--                table and interrupt logic of the controller.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_controller_regs is
  generic (
    G_CLK_KHZ     : positive := 200000;                -- clk_i frequency in kHz
    G_SYNC_STAGES : integer range 2 to 4 := 2;
    G_FIFO_LOG2   : integer range 2 to 12 := 4;        -- TX and RX depth = 2**G_FIFO_LOG2
    G_CMD_LOG2    : integer range 1 to 8 := 3;         -- command and response depth
    G_IBI_LOG2    : integer range 2 to 8 := 4;         -- IBI word depth
    G_DAA_LOG2    : integer range 1 to 7 := 3          -- ENTDAA result depth
  );
  port (
    clk_i       : in  std_logic;
    rst_n_i     : in  std_logic;                       -- async assert, sync release
    -- Register port
    reg_addr_i  : in  std_logic_vector(7 downto 0);
    reg_wr_i    : in  std_logic;
    reg_rd_i    : in  std_logic;
    reg_wdata_i : in  std_logic_vector(31 downto 0);
    reg_rdata_o : out std_logic_vector(31 downto 0);
    reg_err_o   : out std_logic;
    irq_o       : out std_logic;
    -- Bus pads
    scl_i       : in  std_logic;
    scl_o       : out std_logic;
    scl_oe      : out std_logic;
    sda_i       : in  std_logic;
    sda_o       : out std_logic;
    sda_oe      : out std_logic
  );
end entity i3c_controller_regs;

architecture rtl of i3c_controller_regs is

  constant C_NIRQ : positive := 7;

  subtype tim_t is std_logic_vector(11 downto 0);
  -- Reset value of a timing field: never below the minimum of the bit engine
  function tim(ns : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(max2(cyc(G_CLK_KHZ, ns), 4), 12));
  end function tim;

  -- Reset value for an upper limit: rounded down. SCL high below 50 ns keeps I3C
  -- traffic invisible to legacy targets with a spike filter.
  function tim_max(ns : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(max2(((G_CLK_KHZ / 1000) * ns) / 1000, 4), 12));
  end function tim_max;

  -- Next address that is legal as a dynamic address. Between two legal addresses
  -- lies at most one illegal one; above 7'h7D the result saturates at 7'h7F,
  -- which is illegal and therefore ends the assignment.
  function next_da(a : std_logic_vector(6 downto 0)) return std_logic_vector is
    variable n : unsigned(6 downto 0);
  begin
    n := unsigned(a);
    for i in 0 to 2 loop
      if i = 0 or is_valid_da(std_logic_vector(n)) = '0' then
        if n /= 127 then
          n := n + 1;
        end if;
      end if;
    end loop;
    return std_logic_vector(n);
  end function next_da;

  signal en_q, ibien_q, hjack_q             : std_logic;
  signal txfl_q, rxfl_q, cmdfl_q, ibifl_q   : std_logic;
  signal irq_q, irqen_q, irq_set            : std_logic_vector(C_NIRQ-1 downto 0);
  signal odl_q, odh_q, ppl_q, pph_q         : tim_t;
  signal i2l_q, i2h_q, cnd_q, buf_q         : tim_t;
  signal arg_q                              : std_logic_vector(31 downto 0);
  signal da_q                               : std_logic_vector(6 downto 0);
  signal dacnt_q                            : unsigned(7 downto 0);
  signal ibimax_q                           : std_logic_vector(7 downto 0);
  signal acc_q, pay_q                       : std_logic_vector(127 downto 0);
  signal wsel                               : integer range 0 to 63;

  signal cmd_din, cmd_dout                  : std_logic_vector(46 downto 0);
  signal cmd_wr, cmd_empty, cmd_full, cmd_valid, cmd_ready : std_logic;
  signal rsp_din, rsp_dout                  : std_logic_vector(19 downto 0);
  signal rsp_valid, rsp_ready, rsp_empty, rsp_full, rsp_rd : std_logic;
  signal tx_wr, tx_empty, tx_full, tx_valid, tx_ready : std_logic;
  signal tx_dout                            : std_logic_vector(7 downto 0);
  signal rx_din, rx_dout                    : std_logic_vector(7 downto 0);
  signal rx_valid, rx_ready, rx_empty, rx_full, rx_rd : std_logic;
  signal ibi_din, ibi_dout                  : std_logic_vector(9 downto 0);
  signal ibi_valid, ibi_ready, ibi_empty, ibi_full, ibi_rd : std_logic;
  signal ibi_addr                           : std_logic_vector(6 downto 0);
  signal ibi_acc, ibi_pay                   : std_logic;
  signal daa_id                             : std_logic_vector(63 downto 0);
  signal daa_din, daa_dout                  : std_logic_vector(70 downto 0);
  signal daa_valid, daa_empty, daa_full, daa_rd, daa_avail_q : std_logic;
  signal busy, fsm_err, ibi_ovf, hold_err   : std_logic;
  signal rsp_din_status                     : std_logic_vector(3 downto 0);
  signal rsp_din_len                        : std_logic_vector(15 downto 0);

begin

  wsel <= to_integer(unsigned(reg_addr_i(7 downto 2)));

  p_wr : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      en_q     <= '0';
      ibien_q  <= '0';
      hjack_q  <= '0';
      txfl_q   <= '0';
      rxfl_q   <= '0';
      cmdfl_q  <= '0';
      ibifl_q  <= '0';
      irq_q    <= (others => '0');
      irqen_q  <= (others => '0');
      odl_q    <= tim(200);
      odh_q    <= tim_max(41);
      ppl_q    <= tim(40);
      pph_q    <= tim(40);
      i2l_q    <= tim(1300);
      i2h_q    <= tim(1200);
      cnd_q    <= tim(40);
      buf_q    <= tim(80);
      arg_q    <= (others => '0');
      da_q     <= "0001000";
      dacnt_q  <= (others => '0');
      ibimax_q <= x"08";
      acc_q    <= (others => '0');
      pay_q    <= (others => '0');
    elsif rising_edge(clk_i) then
      txfl_q  <= '0';
      rxfl_q  <= '0';
      cmdfl_q <= '0';
      ibifl_q <= '0';
      if reg_wr_i = '1' then
        case wsel is
          when 2 =>
            en_q    <= reg_wdata_i(0);
            ibien_q <= reg_wdata_i(1);
            hjack_q <= reg_wdata_i(2);
            txfl_q  <= reg_wdata_i(3);
            rxfl_q  <= reg_wdata_i(4);
            cmdfl_q <= reg_wdata_i(5);
            ibifl_q <= reg_wdata_i(6);
          when 5 =>
            irqen_q <= reg_wdata_i(C_NIRQ-1 downto 0);
          when 6 =>
            odl_q <= reg_wdata_i(11 downto 0);
            odh_q <= reg_wdata_i(27 downto 16);
          when 7 =>
            ppl_q <= reg_wdata_i(11 downto 0);
            pph_q <= reg_wdata_i(27 downto 16);
          when 8 =>
            i2l_q <= reg_wdata_i(11 downto 0);
            i2h_q <= reg_wdata_i(27 downto 16);
          when 9 =>
            cnd_q <= reg_wdata_i(11 downto 0);
            buf_q <= reg_wdata_i(27 downto 16);
          when 10 =>
            arg_q <= reg_wdata_i;
          when 16 =>
            da_q    <= reg_wdata_i(6 downto 0);
            dacnt_q <= unsigned(reg_wdata_i(15 downto 8));
          when 20 =>
            ibimax_q <= reg_wdata_i(7 downto 0);
          when 24 | 25 | 26 | 27 =>
            for i in 0 to 3 loop
              if wsel = 24 + i then
                acc_q(32*i+31 downto 32*i) <= reg_wdata_i;
              end if;
            end loop;
          when 28 | 29 | 30 | 31 =>
            for i in 0 to 3 loop
              if wsel = 28 + i then
                pay_q(32*i+31 downto 32*i) <= reg_wdata_i;
              end if;
            end loop;
          when others =>
            null;
        end case;
      end if;
      if daa_valid = '1' then
        -- The BCR tells whether the new device may interrupt and sends an MDB
        acc_q(to_integer(unsigned(da_q))) <= daa_id(9);
        pay_q(to_integer(unsigned(da_q))) <= daa_id(10);
        da_q    <= next_da(da_q);
        dacnt_q <= dacnt_q - 1;
      end if;
      if reg_wr_i = '1' and wsel = 4 then
        irq_q <= (irq_q and not reg_wdata_i(C_NIRQ-1 downto 0)) or irq_set;
      else
        irq_q <= irq_q or irq_set;
      end if;
    end if;
  end process p_wr;

  irq_set(0) <= rsp_valid and rsp_ready;
  irq_set(1) <= ibi_valid and ibi_ready and ibi_din(9);
  irq_set(2) <= daa_valid;
  irq_set(3) <= rsp_valid and rsp_ready and to_sl(rsp_din(19 downto 16) /= C_RSP_OK);
  irq_set(4) <= fsm_err;
  irq_set(5) <= ibi_ovf;
  irq_set(6) <= hold_err;

  p_irq : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      irq_o <= '0';
    elsif rising_edge(clk_i) then
      irq_o <= to_sl(unsigned(irq_q and irqen_q) /= 0);
    end if;
  end process p_irq;

  p_rd : process (wsel, reg_wr_i, en_q, ibien_q, hjack_q, daa_empty, ibi_empty, rx_empty, tx_empty,
                  tx_full, rsp_empty, cmd_empty, cmd_full, busy, irq_q, irqen_q, odl_q, odh_q,
                  ppl_q, pph_q, i2l_q, i2h_q, cnd_q, buf_q, arg_q, rsp_dout, rx_dout, ibi_dout,
                  da_q, dacnt_q, daa_dout, ibimax_q, acc_q, pay_q)
  begin
    reg_rdata_o <= (others => '0');
    reg_err_o   <= '0';
    case wsel is
      when 0 =>
        reg_rdata_o <= C_CORE_ID_CONTROLLER;
        reg_err_o   <= reg_wr_i;
      when 1 =>
        reg_rdata_o <= C_CORE_VERSION;
        reg_err_o   <= reg_wr_i;
      when 2 =>
        reg_rdata_o(2 downto 0) <= hjack_q & ibien_q & en_q;
      when 3 =>
        reg_rdata_o(8 downto 0) <= daa_empty & ibi_empty & rx_empty & tx_empty & tx_full
                                   & rsp_empty & cmd_empty & cmd_full & busy;
        reg_err_o <= reg_wr_i;
      when 4  => reg_rdata_o(C_NIRQ-1 downto 0) <= irq_q;
      when 5  => reg_rdata_o(C_NIRQ-1 downto 0) <= irqen_q;
      when 6  => reg_rdata_o <= x"0" & odh_q & x"0" & odl_q;
      when 7  => reg_rdata_o <= x"0" & pph_q & x"0" & ppl_q;
      when 8  => reg_rdata_o <= x"0" & i2h_q & x"0" & i2l_q;
      when 9  => reg_rdata_o <= x"0" & buf_q & x"0" & cnd_q;
      when 10 => reg_rdata_o <= arg_q;
      when 11 => reg_err_o   <= cmd_full and reg_wr_i;  -- CMD, lost when full
      when 12 =>
        reg_rdata_o(31) <= rsp_empty;
        if rsp_empty = '0' then
          reg_rdata_o(19 downto 0) <= rsp_dout;
        end if;
        reg_err_o <= reg_wr_i;
      when 13 => reg_err_o <= tx_full and reg_wr_i;     -- TXDATA, lost when full
      when 14 =>
        reg_rdata_o(31) <= rx_empty;
        if rx_empty = '0' then
          reg_rdata_o(7 downto 0) <= rx_dout;
        end if;
        reg_err_o <= reg_wr_i;
      when 15 =>
        reg_rdata_o(31) <= ibi_empty;
        if ibi_empty = '0' then
          reg_rdata_o(9 downto 0) <= ibi_dout;
        end if;
        reg_err_o <= reg_wr_i;
      when 16 =>
        reg_rdata_o(15 downto 0) <= std_logic_vector(dacnt_q) & '0' & da_q;
      when 17 =>
        if daa_empty = '0' then
          reg_rdata_o <= daa_dout(47 downto 16);
        end if;
        reg_err_o <= reg_wr_i;
      when 18 =>
        if daa_empty = '0' then
          reg_rdata_o <= daa_dout(15 downto 0) & daa_dout(63 downto 48);
        end if;
        reg_err_o <= reg_wr_i;
      when 19 =>
        reg_rdata_o(31) <= daa_empty;
        if daa_empty = '0' then
          reg_rdata_o(6 downto 0) <= daa_dout(70 downto 64);
        end if;
        reg_err_o <= reg_wr_i;
      when 20 => reg_rdata_o(7 downto 0) <= ibimax_q;
      when 24 => reg_rdata_o <= acc_q(31 downto 0);
      when 25 => reg_rdata_o <= acc_q(63 downto 32);
      when 26 => reg_rdata_o <= acc_q(95 downto 64);
      when 27 => reg_rdata_o <= acc_q(127 downto 96);
      when 28 => reg_rdata_o <= pay_q(31 downto 0);
      when 29 => reg_rdata_o <= pay_q(63 downto 32);
      when 30 => reg_rdata_o <= pay_q(95 downto 64);
      when 31 => reg_rdata_o <= pay_q(127 downto 96);
      when others => reg_err_o <= '1';
    end case;
  end process p_rd;

  cmd_wr    <= reg_wr_i and to_sl(wsel = 11);
  cmd_din   <= reg_wdata_i(14 downto 0) & arg_q;
  cmd_valid <= not cmd_empty;
  rsp_din   <= rsp_din_status & rsp_din_len;
  rsp_ready <= not rsp_full;
  rsp_rd    <= reg_rd_i and to_sl(wsel = 12);
  tx_wr     <= reg_wr_i and to_sl(wsel = 13);
  tx_valid  <= not tx_empty;
  rx_ready  <= not rx_full;
  rx_rd     <= reg_rd_i and to_sl(wsel = 14);
  ibi_ready <= not ibi_full;
  ibi_rd    <= reg_rd_i and to_sl(wsel = 15);
  ibi_acc   <= acc_q(to_integer(unsigned(ibi_addr)));
  ibi_pay   <= pay_q(to_integer(unsigned(ibi_addr)));
  daa_din   <= da_q & daa_id;
  daa_rd    <= reg_rd_i and to_sl(wsel = 19);
  -- An address is offered only while its result can also be stored
  p_avail : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      daa_avail_q <= '0';
    elsif rising_edge(clk_i) then
      daa_avail_q <= to_sl(dacnt_q /= 0) and is_valid_da(da_q) and not daa_full;
    end if;
  end process p_avail;

  u_cmdf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 47,
      G_DEPTH_LOG2 => G_CMD_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => cmdfl_q,
      wr_i    => cmd_wr,
      data_i  => cmd_din,
      rd_i    => cmd_ready,
      data_o  => cmd_dout,
      empty_o => cmd_empty,
      full_o  => cmd_full,
      level_o => open
    );

  u_rspf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 20,
      G_DEPTH_LOG2 => G_CMD_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => cmdfl_q,
      wr_i    => rsp_valid,
      data_i  => rsp_din,
      rd_i    => rsp_rd,
      data_o  => rsp_dout,
      empty_o => rsp_empty,
      full_o  => rsp_full,
      level_o => open
    );

  u_txf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 8,
      G_DEPTH_LOG2 => G_FIFO_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => txfl_q,
      wr_i    => tx_wr,
      data_i  => reg_wdata_i(7 downto 0),
      rd_i    => tx_ready,
      data_o  => tx_dout,
      empty_o => tx_empty,
      full_o  => tx_full,
      level_o => open
    );

  u_rxf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 8,
      G_DEPTH_LOG2 => G_FIFO_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => rxfl_q,
      wr_i    => rx_valid,
      data_i  => rx_din,
      rd_i    => rx_rd,
      data_o  => rx_dout,
      empty_o => rx_empty,
      full_o  => rx_full,
      level_o => open
    );

  u_ibif : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 10,
      G_DEPTH_LOG2 => G_IBI_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => ibifl_q,
      wr_i    => ibi_valid,
      data_i  => ibi_din,
      rd_i    => ibi_rd,
      data_o  => ibi_dout,
      empty_o => ibi_empty,
      full_o  => ibi_full,
      level_o => open
    );

  u_daaf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 71,
      G_DEPTH_LOG2 => G_DAA_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => ibifl_q,
      wr_i    => daa_valid,
      data_i  => daa_din,
      rd_i    => daa_rd,
      data_o  => daa_dout,
      empty_o => daa_empty,
      full_o  => daa_full,
      level_o => open
    );

  u_core : entity work.i3c_controller_core
    generic map (
      G_CLK_KHZ     => G_CLK_KHZ,
      G_SYNC_STAGES => G_SYNC_STAGES
    )
    port map (
      clk_i            => clk_i,
      rst_n_i          => rst_n_i,
      enable_i         => en_q,
      t_od_low_i       => odl_q,
      t_od_high_i      => odh_q,
      t_pp_low_i       => ppl_q,
      t_pp_high_i      => pph_q,
      t_i2_low_i       => i2l_q,
      t_i2_high_i      => i2h_q,
      t_cond_i         => cnd_q,
      t_buf_i          => buf_q,
      cmd_valid_i      => cmd_valid,
      cmd_ready_o      => cmd_ready,
      cmd_op_i         => cmd_dout(41 downto 40),
      cmd_addr_i       => cmd_dout(38 downto 32),
      cmd_rnw_i        => cmd_dout(39),
      cmd_i2c_i        => cmd_dout(42),
      cmd_hdr7e_i      => cmd_dout(43),
      cmd_stop_i       => cmd_dout(44),
      cmd_ccc_en_i     => cmd_dout(45),
      cmd_ccc_i        => cmd_dout(7 downto 0),
      cmd_db_en_i      => cmd_dout(46),
      cmd_db_i         => cmd_dout(15 downto 8),
      cmd_len_i        => cmd_dout(31 downto 16),
      rsp_valid_o      => rsp_valid,
      rsp_ready_i      => rsp_ready,
      rsp_status_o     => rsp_din_status,
      rsp_len_o        => rsp_din_len,
      tx_data_i        => tx_dout,
      tx_valid_i       => tx_valid,
      tx_ready_o       => tx_ready,
      rx_data_o        => rx_din,
      rx_valid_o       => rx_valid,
      rx_ready_i       => rx_ready,
      daa_addr_i       => da_q,
      daa_addr_valid_i => daa_avail_q,
      daa_valid_o      => daa_valid,
      daa_id_o         => daa_id,
      ibi_en_i         => ibien_q,
      ibi_addr_o       => ibi_addr,
      ibi_accept_i     => ibi_acc,
      ibi_payload_i    => ibi_pay,
      ibi_max_i        => ibimax_q,
      hj_accept_i      => hjack_q,
      ibi_valid_o      => ibi_valid,
      ibi_ready_i      => ibi_ready,
      ibi_data_o       => ibi_din,
      ibi_ovf_o        => ibi_ovf,
      busy_o           => busy,
      hold_err_o       => hold_err,
      fsm_err_o        => fsm_err,
      scl_i            => scl_i,
      sda_i            => sda_i,
      scl_o            => scl_o,
      scl_oe           => scl_oe,
      sda_o            => sda_o,
      sda_oe           => sda_oe
    );

end architecture rtl;
