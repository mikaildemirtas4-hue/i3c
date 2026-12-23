--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_target_regs.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-006, 109, 143, 300-302, 304-309, 404
-- Description  : Register file, transmit and receive FIFO and interrupt
--                logic of the target.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_target_regs is
  generic (
    G_FIFO_LOG2       : integer range 2 to 12 := 4;    -- FIFO depth = 2**G_FIFO_LOG2
    G_ENABLE_RST      : boolean := false;              -- CTRL.EN after reset
    G_CLK_KHZ         : positive := 200000;            -- clk_i frequency in kHz
    G_SYNC_STAGES     : integer range 2 to 4 := 2;
    G_FILTER_NS       : natural  := 50;                -- I2C spike filter, 0 = none
    G_STATIC_ADDR     : std_logic_vector(6 downto 0)  := "1101000"; -- 0 = none
    G_PID             : std_logic_vector(47 downto 0) := x"000000000000";
    G_BCR             : std_logic_vector(7 downto 0)  := x"07";
    G_DCR             : std_logic_vector(7 downto 0)  := x"00";
    G_MWL             : natural range 0 to 65535 := 256; -- 0 = no limit
    G_MRL             : natural range 0 to 65535 := 256; -- 0 = no limit
    G_IBI_PAYLOAD_MAX : natural range 0 to 32 := 4;    -- bytes after the MDB
    G_I2C_EN          : boolean := true;
    G_HJ_EN           : boolean := true;
    G_TE6_EN          : boolean := true;               -- monitor own push-pull data
    G_QUIET_RECOVERY  : boolean := true;               -- TE0/TE1 exit after 60 us quiet
    G_MXDS_WR         : std_logic_vector(7 downto 0) := x"00";
    G_MXDS_RD         : std_logic_vector(7 downto 0) := x"38";
    G_RST_T_PERIPH    : std_logic_vector(7 downto 0) := x"01";
    G_RST_T_CHIP      : std_logic_vector(7 downto 0) := x"01"
  );
  port (
    clk_i        : in  std_logic;
    rst_n_i      : in  std_logic;                      -- async assert, sync release
    -- Register port
    reg_addr_i   : in  std_logic_vector(7 downto 0);
    reg_wr_i     : in  std_logic;
    reg_rd_i     : in  std_logic;
    reg_wdata_i  : in  std_logic_vector(31 downto 0);
    reg_rdata_o  : out std_logic_vector(31 downto 0);
    reg_err_o    : out std_logic;
    irq_o        : out std_logic;
    rst_periph_o : out std_logic;
    rst_chip_o   : out std_logic;
    -- Bus pads
    scl_i        : in  std_logic;
    sda_i        : in  std_logic;
    sda_o        : out std_logic;
    sda_oe       : out std_logic
  );
end entity i3c_target_regs;

architecture rtl of i3c_target_regs is

  constant C_NIRQ   : positive := 17;
  constant C_PWORDS : positive := (max2(G_IBI_PAYLOAD_MAX, 1) + 3) / 4;

  signal en_q, ibi_req_q, hj_req_q  : std_logic;
  signal txfl_q, rxfl_q             : std_logic;
  signal irq_q, irqen_q, irq_set    : std_logic_vector(C_NIRQ-1 downto 0);
  signal mdb_q, len_q, smsb_q       : std_logic_vector(7 downto 0);
  signal pend_q                     : std_logic_vector(3 downto 0);
  signal pay_q                      : std_logic_vector(32*C_PWORDS-1 downto 0);
  signal err_cnt_q                  : unsigned(15 downto 0);
  signal req_ack_q                  : std_logic;
  signal da_d_q                     : std_logic_vector(7 downto 0);

  signal rx_data                    : std_logic_vector(7 downto 0);
  signal rx_valid, rx_ready, rx_end, rx_err : std_logic;
  signal rxf_wr, rxf_rd, rxf_empty, rxf_full : std_logic;
  signal rxf_din, rxf_dout          : std_logic_vector(9 downto 0);
  signal rxf_level                  : std_logic_vector(G_FIFO_LOG2 downto 0);
  signal txf_wr, txf_empty, txf_full, tx_ready, tx_valid, tx_end : std_logic;
  signal txf_dout                   : std_logic_vector(8 downto 0);
  signal txf_level                  : std_logic_vector(G_FIFO_LOG2 downto 0);
  signal ibi_done, hj_done, req_ack : std_logic;
  signal da                         : std_logic_vector(6 downto 0);
  signal da_vld, en_ibi, en_hj, busy : std_logic;
  signal mwl, mrl                   : std_logic_vector(15 downto 0);
  signal act_state                  : std_logic_vector(1 downto 0);
  signal te_err                     : std_logic_vector(6 downto 0);
  signal stall_err, rx_ovf, fsm_err, rst_periph, rst_chip : std_logic;
  signal wsel                       : integer range 0 to 63;
  signal wr_ok                      : std_logic;

begin

  wsel  <= to_integer(unsigned(reg_addr_i(7 downto 2)));
  wr_ok <= reg_wr_i;

  -- Write side -------------------------------------------------------------------
  p_wr : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      en_q      <= to_sl(G_ENABLE_RST);
      ibi_req_q <= '0';
      hj_req_q  <= '0';
      txfl_q    <= '0';
      rxfl_q    <= '0';
      irq_q     <= (others => '0');
      irqen_q   <= (others => '0');
      mdb_q     <= (others => '0');
      len_q     <= (others => '0');
      smsb_q    <= (others => '0');
      pend_q    <= (others => '0');
      pay_q     <= (others => '0');
      err_cnt_q <= (others => '0');
      req_ack_q <= '0';
      da_d_q    <= (others => '0');
    elsif rising_edge(clk_i) then
      txfl_q <= '0';
      rxfl_q <= '0';
      da_d_q <= da_vld & da;
      if wr_ok = '1' then
        case wsel is
          when 2 =>
            en_q      <= reg_wdata_i(0);
            ibi_req_q <= reg_wdata_i(1);
            hj_req_q  <= reg_wdata_i(2);
            txfl_q    <= reg_wdata_i(3);
            rxfl_q    <= reg_wdata_i(4);
          when 5 =>
            irqen_q <= reg_wdata_i(C_NIRQ-1 downto 0);
          when 7 =>
            mdb_q  <= reg_wdata_i(7 downto 0);
            len_q  <= reg_wdata_i(15 downto 8);
            pend_q <= reg_wdata_i(19 downto 16);
            smsb_q <= reg_wdata_i(31 downto 24);
          when others =>
            null;
        end case;
        for i in 0 to C_PWORDS-1 loop
          if wsel = 16 + i then
            pay_q(32*i+31 downto 32*i) <= reg_wdata_i;
          end if;
        end loop;
      end if;
      if ibi_done = '1' then
        ibi_req_q <= '0';
        req_ack_q <= req_ack;
      end if;
      if hj_done = '1' then
        hj_req_q  <= '0';
        req_ack_q <= req_ack;
      end if;
      -- A new event wins over a simultaneous clear
      if wr_ok = '1' and wsel = 4 then
        irq_q <= (irq_q and not reg_wdata_i(C_NIRQ-1 downto 0)) or irq_set;
      else
        irq_q <= irq_q or irq_set;
      end if;
      if wr_ok = '1' and wsel = 11 then
        err_cnt_q <= (others => '0');
      elsif te_err /= "0000000" and err_cnt_q /= x"FFFF" then
        err_cnt_q <= err_cnt_q + 1;
      end if;
    end if;
  end process p_wr;

  irq_set(0)           <= rx_end;
  irq_set(1)           <= tx_end;
  irq_set(2)           <= ibi_done;
  irq_set(3)           <= hj_done;
  irq_set(4)           <= to_sl(da_d_q /= (da_vld & da));
  irq_set(5)           <= rx_ovf;
  irq_set(6)           <= stall_err;
  irq_set(7)           <= fsm_err;
  irq_set(14 downto 8) <= te_err;
  irq_set(15)          <= rst_periph;
  irq_set(16)          <= rst_chip;

  p_irq : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      irq_o <= '0';
    elsif rising_edge(clk_i) then
      irq_o <= to_sl(unsigned(irq_q and irqen_q) /= 0);
    end if;
  end process p_irq;

  -- Read side ---------------------------------------------------------------------
  p_rd : process (wsel, reg_wr_i, en_q, ibi_req_q, hj_req_q, da, da_vld, en_ibi, en_hj, act_state,
                  busy, txf_full, txf_empty, rxf_empty, req_ack_q, irq_q, irqen_q, mwl, mrl, mdb_q,
                  len_q, pend_q, smsb_q, rxf_dout, rxf_level, txf_level, err_cnt_q, pay_q)
  begin
    reg_rdata_o <= (others => '0');
    reg_err_o   <= '0';
    case wsel is
      when 0 =>
        reg_rdata_o <= C_CORE_ID_TARGET;
        reg_err_o   <= reg_wr_i;
      when 1 =>
        reg_rdata_o <= C_CORE_VERSION;
        reg_err_o   <= reg_wr_i;
      when 2 =>
        reg_rdata_o(2 downto 0) <= hj_req_q & ibi_req_q & en_q;
      when 3 =>
        reg_rdata_o(16 downto 0) <= req_ack_q & rxf_empty & txf_empty & txf_full & busy & act_state
                                    & en_hj & en_ibi & da_vld & da;
        reg_err_o <= reg_wr_i;
      when 4 =>
        reg_rdata_o(C_NIRQ-1 downto 0) <= irq_q;
      when 5 =>
        reg_rdata_o(C_NIRQ-1 downto 0) <= irqen_q;
      when 6 =>
        reg_rdata_o <= mrl & mwl;
        reg_err_o   <= reg_wr_i;
      when 7 =>
        reg_rdata_o <= smsb_q & x"0" & pend_q & len_q & mdb_q;
      when 8 =>
        reg_err_o <= txf_full and reg_wr_i;            -- TXDATA, byte lost when full
      when 9 =>
        reg_rdata_o(31) <= rxf_empty;
        if rxf_empty = '0' then
          reg_rdata_o(9 downto 0) <= rxf_dout;
        end if;
        reg_err_o <= reg_wr_i;
      when 10 =>
        reg_rdata_o(G_FIFO_LOG2 downto 0)       <= rxf_level;
        reg_rdata_o(16+G_FIFO_LOG2 downto 16)   <= txf_level;
        reg_err_o <= reg_wr_i;
      when 11 =>
        reg_rdata_o(15 downto 0) <= std_logic_vector(err_cnt_q);
      when 12 =>
        reg_rdata_o <= G_PID(31 downto 0);
        reg_err_o   <= reg_wr_i;
      when 13 =>
        reg_rdata_o(15 downto 0) <= G_PID(47 downto 32);
        reg_err_o   <= reg_wr_i;
      when 14 =>
        reg_rdata_o(22 downto 0) <= G_STATIC_ADDR & G_DCR & G_BCR;
        reg_err_o   <= reg_wr_i;
      when others =>
        reg_err_o <= '1';
        for i in 0 to C_PWORDS-1 loop
          if wsel = 16 + i then
            reg_err_o   <= '0';
            reg_rdata_o <= pay_q(32*i+31 downto 32*i);
          end if;
        end loop;
    end case;
  end process p_rd;

  -- FIFOs ----------------------------------------------------------------------------
  -- Two free places are needed: one for the byte, one for the end marker.
  rx_ready <= to_sl(unsigned(rxf_level) <= 2**G_FIFO_LOG2 - 2);
  rxf_wr   <= rx_valid or rx_end;
  rxf_din  <= rx_err & rx_end & rx_data when rx_end = '0' else rx_err & rx_end & x"00";
  rxf_rd   <= reg_rd_i and to_sl(wsel = 9);
  txf_wr   <= wr_ok and to_sl(wsel = 8);
  tx_valid <= not txf_empty;

  u_rxf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 10,
      G_DEPTH_LOG2 => G_FIFO_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => rxfl_q,
      wr_i    => rxf_wr,
      data_i  => rxf_din,
      rd_i    => rxf_rd,
      data_o  => rxf_dout,
      empty_o => rxf_empty,
      full_o  => rxf_full,
      level_o => rxf_level
    );

  u_txf : entity work.i3c_fifo
    generic map (
      G_WIDTH      => 9,
      G_DEPTH_LOG2 => G_FIFO_LOG2
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      flush_i => txfl_q,
      wr_i    => txf_wr,
      data_i  => reg_wdata_i(8 downto 0),
      rd_i    => tx_ready,
      data_o  => txf_dout,
      empty_o => txf_empty,
      full_o  => txf_full,
      level_o => txf_level
    );

  u_core : entity work.i3c_target_core
    generic map (
      G_CLK_KHZ         => G_CLK_KHZ,
      G_SYNC_STAGES     => G_SYNC_STAGES,
      G_FILTER_NS       => G_FILTER_NS,
      G_STATIC_ADDR     => G_STATIC_ADDR,
      G_PID             => G_PID,
      G_BCR             => G_BCR,
      G_DCR             => G_DCR,
      G_MWL             => G_MWL,
      G_MRL             => G_MRL,
      G_IBI_PAYLOAD_MAX => G_IBI_PAYLOAD_MAX,
      G_I2C_EN          => G_I2C_EN,
      G_HJ_EN           => G_HJ_EN,
      G_TE6_EN          => G_TE6_EN,
      G_QUIET_RECOVERY  => G_QUIET_RECOVERY,
      G_MXDS_WR         => G_MXDS_WR,
      G_MXDS_RD         => G_MXDS_RD,
      G_RST_T_PERIPH    => G_RST_T_PERIPH,
      G_RST_T_CHIP      => G_RST_T_CHIP
    )
    port map (
      clk_i         => clk_i,
      rst_n_i       => rst_n_i,
      enable_i      => en_q,
      scl_i         => scl_i,
      sda_i         => sda_i,
      sda_o         => sda_o,
      sda_oe        => sda_oe,
      rx_data_o     => rx_data,
      rx_valid_o    => rx_valid,
      rx_ready_i    => rx_ready,
      rx_end_o      => rx_end,
      rx_err_o      => rx_err,
      tx_data_i     => txf_dout(7 downto 0),
      tx_last_i     => txf_dout(8),
      tx_valid_i    => tx_valid,
      tx_ready_o    => tx_ready,
      tx_end_o      => tx_end,
      ibi_req_i     => ibi_req_q,
      ibi_mdb_i     => mdb_q,
      ibi_len_i     => len_q,
      ibi_payload_i => pay_q(8*max2(G_IBI_PAYLOAD_MAX, 1)-1 downto 0),
      ibi_done_o    => ibi_done,
      hj_req_i      => hj_req_q,
      hj_done_o     => hj_done,
      req_ack_o     => req_ack,
      pend_int_i    => pend_q,
      status_msb_i  => smsb_q,
      da_o          => da,
      da_vld_o      => da_vld,
      mwl_o         => mwl,
      mrl_o         => mrl,
      en_ibi_o      => en_ibi,
      en_hj_o       => en_hj,
      act_state_o   => act_state,
      busy_o        => busy,
      te_err_o      => te_err,
      stall_err_o   => stall_err,
      rx_ovf_o      => rx_ovf,
      fsm_err_o     => fsm_err,
      rst_periph_o  => rst_periph,
      rst_chip_o    => rst_chip
    );

  rst_periph_o <= rst_periph;
  rst_chip_o   <= rst_chip;

end architecture rtl;
