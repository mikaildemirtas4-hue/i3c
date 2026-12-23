--------------------------------------------------------------------------------
-- Project      : I3C VIP
-- File         : i3c_dut_wrap.vhd
-- Author       : Mikail Demirtaş
-- Created      : 2026-12-22
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Standard     : VHDL-2008
-- Description  : Fixes the generics of i3c_target_core for the conversion to
--                Verilog.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
-- Fixes the generics of i3c_target_core for conversion to Verilog
entity i3c_dut_wrap is
  port (
    clk_i, rst_n_i, scl_i, sda_i : in std_logic;
    sda_o, sda_oe : out std_logic;
    rx_data_o : out std_logic_vector(7 downto 0);
    rx_valid_o : out std_logic;
    rx_ready_i : in std_logic;
    rx_end_o, rx_err_o : out std_logic;
    tx_data_i : in std_logic_vector(7 downto 0);
    tx_last_i, tx_valid_i : in std_logic;
    tx_ready_o, tx_end_o : out std_logic;
    ibi_req_i : in std_logic;
    ibi_mdb_i, ibi_len_i : in std_logic_vector(7 downto 0);
    ibi_payload_i : in std_logic_vector(31 downto 0);
    ibi_done_o : out std_logic;
    hj_req_i : in std_logic;
    hj_done_o, req_ack_o : out std_logic;
    da_o : out std_logic_vector(6 downto 0);
    da_vld_o, busy_o : out std_logic;
    te_err_o : out std_logic_vector(6 downto 0);
    stall_err_o, rx_ovf_o, fsm_err_o, rst_periph_o, rst_chip_o : out std_logic);
end entity;
architecture rtl of i3c_dut_wrap is
begin
  u : entity work.i3c_target_core
    generic map (G_CLK_KHZ => 200000, G_FILTER_NS => 50, G_STATIC_ADDR => "1101000",
                 G_PID => x"04A500042000", G_BCR => x"07", G_DCR => x"5A")
    port map (clk_i => clk_i, rst_n_i => rst_n_i, enable_i => '1', scl_i => scl_i, sda_i => sda_i,
      sda_o => sda_o, sda_oe => sda_oe, rx_data_o => rx_data_o, rx_valid_o => rx_valid_o,
      rx_ready_i => rx_ready_i, rx_end_o => rx_end_o, rx_err_o => rx_err_o, tx_data_i => tx_data_i,
      tx_last_i => tx_last_i, tx_valid_i => tx_valid_i, tx_ready_o => tx_ready_o, tx_end_o => tx_end_o,
      ibi_req_i => ibi_req_i, ibi_mdb_i => ibi_mdb_i, ibi_len_i => ibi_len_i, ibi_payload_i => ibi_payload_i,
      ibi_done_o => ibi_done_o, hj_req_i => hj_req_i, hj_done_o => hj_done_o, req_ack_o => req_ack_o,
      pend_int_i => "0000", status_msb_i => x"00", da_o => da_o, da_vld_o => da_vld_o, mwl_o => open,
      mrl_o => open, en_ibi_o => open, en_hj_o => open, act_state_o => open, busy_o => busy_o,
      te_err_o => te_err_o, stall_err_o => stall_err_o, rx_ovf_o => rx_ovf_o, fsm_err_o => fsm_err_o,
      rst_periph_o => rst_periph_o, rst_chip_o => rst_chip_o);
end architecture;
