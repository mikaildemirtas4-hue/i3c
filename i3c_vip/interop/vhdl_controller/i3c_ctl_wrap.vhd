--------------------------------------------------------------------------------
-- Project      : I3C VIP
-- File         : i3c_ctl_wrap.vhd
-- Author       : Mikail Demirtaş
-- Created      : 2026-12-22
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Standard     : VHDL-2008
-- Description  : Fixes the generics of i3c_controller_core for the
--                conversion to Verilog.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
-- Fixes the generics of i3c_controller_core for conversion to Verilog
entity i3c_ctl_wrap is
  port (
    clk_i            : in  std_logic;
    rst_n_i          : in  std_logic;
    enable_i         : in  std_logic;
    -- Bus timing in clk_i cycles, see i3c_ctrl_bit
    t_od_low_i       : in  std_logic_vector(11 downto 0);
    t_od_high_i      : in  std_logic_vector(11 downto 0);
    t_pp_low_i       : in  std_logic_vector(11 downto 0);
    t_pp_high_i      : in  std_logic_vector(11 downto 0);
    t_i2_low_i       : in  std_logic_vector(11 downto 0);
    t_i2_high_i      : in  std_logic_vector(11 downto 0);
    t_cond_i         : in  std_logic_vector(11 downto 0);
    t_buf_i          : in  std_logic_vector(11 downto 0);
    -- Command
    cmd_valid_i      : in  std_logic;
    cmd_ready_o      : out std_logic;
    cmd_op_i         : in  std_logic_vector(1 downto 0);   -- C_OP_*
    cmd_addr_i       : in  std_logic_vector(6 downto 0);
    cmd_rnw_i        : in  std_logic;
    cmd_i2c_i        : in  std_logic;                      -- legacy I2C target
    cmd_hdr7e_i      : in  std_logic;                      -- send 7'h7E/W first
    cmd_stop_i       : in  std_logic;                      -- '0' keeps the bus for the next command
    cmd_ccc_en_i     : in  std_logic;
    cmd_ccc_i        : in  std_logic_vector(7 downto 0);
    cmd_db_en_i      : in  std_logic;                      -- defining byte present
    cmd_db_i         : in  std_logic_vector(7 downto 0);
    cmd_len_i        : in  std_logic_vector(15 downto 0);
    -- Response, one per command
    rsp_valid_o      : out std_logic;
    rsp_ready_i      : in  std_logic;
    rsp_status_o     : out std_logic_vector(3 downto 0);   -- C_RSP_*
    rsp_len_o        : out std_logic_vector(15 downto 0);
    -- Write and read data
    tx_data_i        : in  std_logic_vector(7 downto 0);
    tx_valid_i       : in  std_logic;
    tx_ready_o       : out std_logic;
    rx_data_o        : out std_logic_vector(7 downto 0);
    rx_valid_o       : out std_logic;
    rx_ready_i       : in  std_logic;
    -- Dynamic address assignment
    daa_addr_i       : in  std_logic_vector(6 downto 0);   -- next address to assign
    daa_addr_valid_i : in  std_logic;
    daa_valid_o      : out std_logic;                      -- pulse: address accepted
    daa_id_o         : out std_logic_vector(63 downto 0);  -- PID & BCR & DCR
    -- In-Band Interrupt and Hot-Join
    ibi_en_i         : in  std_logic;                      -- serve requests on an idle bus
    ibi_addr_o       : out std_logic_vector(6 downto 0);   -- requester under decision
    ibi_accept_i     : in  std_logic;                      -- answer for ibi_addr_o
    ibi_payload_i    : in  std_logic;                      -- ibi_addr_o sends an MDB
    ibi_max_i        : in  std_logic_vector(7 downto 0);   -- abort after this many bytes
    hj_accept_i      : in  std_logic;
    ibi_valid_o      : out std_logic;
    ibi_ready_i      : in  std_logic;
    ibi_data_o       : out std_logic_vector(9 downto 0);   -- last & header & byte
    ibi_ovf_o        : out std_logic;                      -- pulse: word lost, stream not ready
    -- Status
    busy_o           : out std_logic;
    hold_err_o       : out std_logic;                      -- pulse: kept bus freed after 90 us
    fsm_err_o        : out std_logic;
    -- Bus pads
    scl_i            : in  std_logic;
    sda_i            : in  std_logic;
    scl_o            : out std_logic;
    scl_oe           : out std_logic;
    sda_o            : out std_logic;
    sda_oe           : out std_logic
  );
end entity i3c_ctl_wrap;

architecture rtl of i3c_ctl_wrap is
begin
  u : entity work.i3c_controller_core
    generic map (G_CLK_KHZ => 200000)
    port map (
      clk_i => clk_i,
      rst_n_i => rst_n_i,
      enable_i => enable_i,
      t_od_low_i => t_od_low_i,
      t_od_high_i => t_od_high_i,
      t_pp_low_i => t_pp_low_i,
      t_pp_high_i => t_pp_high_i,
      t_i2_low_i => t_i2_low_i,
      t_i2_high_i => t_i2_high_i,
      t_cond_i => t_cond_i,
      t_buf_i => t_buf_i,
      cmd_valid_i => cmd_valid_i,
      cmd_ready_o => cmd_ready_o,
      cmd_op_i => cmd_op_i,
      cmd_addr_i => cmd_addr_i,
      cmd_rnw_i => cmd_rnw_i,
      cmd_i2c_i => cmd_i2c_i,
      cmd_hdr7e_i => cmd_hdr7e_i,
      cmd_stop_i => cmd_stop_i,
      cmd_ccc_en_i => cmd_ccc_en_i,
      cmd_ccc_i => cmd_ccc_i,
      cmd_db_en_i => cmd_db_en_i,
      cmd_db_i => cmd_db_i,
      cmd_len_i => cmd_len_i,
      rsp_valid_o => rsp_valid_o,
      rsp_ready_i => rsp_ready_i,
      rsp_status_o => rsp_status_o,
      rsp_len_o => rsp_len_o,
      tx_data_i => tx_data_i,
      tx_valid_i => tx_valid_i,
      tx_ready_o => tx_ready_o,
      rx_data_o => rx_data_o,
      rx_valid_o => rx_valid_o,
      rx_ready_i => rx_ready_i,
      daa_addr_i => daa_addr_i,
      daa_addr_valid_i => daa_addr_valid_i,
      daa_valid_o => daa_valid_o,
      daa_id_o => daa_id_o,
      ibi_en_i => ibi_en_i,
      ibi_addr_o => ibi_addr_o,
      ibi_accept_i => ibi_accept_i,
      ibi_payload_i => ibi_payload_i,
      ibi_max_i => ibi_max_i,
      hj_accept_i => hj_accept_i,
      ibi_valid_o => ibi_valid_o,
      ibi_ready_i => ibi_ready_i,
      ibi_data_o => ibi_data_o,
      ibi_ovf_o => ibi_ovf_o,
      busy_o => busy_o,
      hold_err_o => hold_err_o,
      fsm_err_o => fsm_err_o,
      scl_i => scl_i,
      sda_i => sda_i,
      scl_o => scl_o,
      scl_oe => scl_oe,
      sda_o => sda_o,
      sda_oe => sda_oe
    );
end architecture rtl;
