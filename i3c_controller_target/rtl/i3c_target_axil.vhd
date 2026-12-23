--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_target_axil.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-003, 006, 007, 300
-- Description  : Top level of the I3C target with AXI4-Lite host interface.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity i3c_target_axil is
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
    clk_i         : in  std_logic;
    rst_n_i       : in  std_logic;                     -- active low, may be asynchronous
    -- Host bus
    s_axi_awaddr  : in  std_logic_vector(7 downto 0);
    s_axi_awvalid : in  std_logic;
    s_axi_awready : out std_logic;
    s_axi_wdata   : in  std_logic_vector(31 downto 0);
    s_axi_wstrb   : in  std_logic_vector(3 downto 0);
    s_axi_wvalid  : in  std_logic;
    s_axi_wready  : out std_logic;
    s_axi_bresp   : out std_logic_vector(1 downto 0);
    s_axi_bvalid  : out std_logic;
    s_axi_bready  : in  std_logic;
    s_axi_araddr  : in  std_logic_vector(7 downto 0);
    s_axi_arvalid : in  std_logic;
    s_axi_arready : out std_logic;
    s_axi_rdata   : out std_logic_vector(31 downto 0);
    s_axi_rresp   : out std_logic_vector(1 downto 0);
    s_axi_rvalid  : out std_logic;
    s_axi_rready  : in  std_logic;
    irq_o         : out std_logic;                     -- level, active high
    rst_periph_o  : out std_logic;                     -- pulse: Target Reset, peripheral
    rst_chip_o    : out std_logic;                     -- pulse: Target Reset, whole target
    -- Bus pads: driven to sda_o while sda_oe = '1', high impedance otherwise
    scl_i         : in  std_logic;
    sda_i         : in  std_logic;
    sda_o         : out std_logic;
    sda_oe        : out std_logic
  );
end entity i3c_target_axil;

architecture rtl of i3c_target_axil is
  signal rst_n              : std_logic;
  signal reg_addr           : std_logic_vector(7 downto 0);
  signal reg_wr, reg_rd     : std_logic;
  signal reg_wdata          : std_logic_vector(31 downto 0);
  signal reg_rdata          : std_logic_vector(31 downto 0);
  signal reg_err            : std_logic;
begin

  u_rst : entity work.i3c_rst_sync
    generic map (
      G_STAGES => G_SYNC_STAGES
    )
    port map (
      clk_i   => clk_i,
      rst_n_i => rst_n_i,
      rst_n_o => rst_n
    );

  u_bus : entity work.i3c_axil_slave
    port map (
      clk_i         => clk_i,
      rst_n_i       => rst_n,
      s_axi_awaddr  => s_axi_awaddr,
      s_axi_awvalid => s_axi_awvalid,
      s_axi_awready => s_axi_awready,
      s_axi_wdata   => s_axi_wdata,
      s_axi_wstrb   => s_axi_wstrb,
      s_axi_wvalid  => s_axi_wvalid,
      s_axi_wready  => s_axi_wready,
      s_axi_bresp   => s_axi_bresp,
      s_axi_bvalid  => s_axi_bvalid,
      s_axi_bready  => s_axi_bready,
      s_axi_araddr  => s_axi_araddr,
      s_axi_arvalid => s_axi_arvalid,
      s_axi_arready => s_axi_arready,
      s_axi_rdata   => s_axi_rdata,
      s_axi_rresp   => s_axi_rresp,
      s_axi_rvalid  => s_axi_rvalid,
      s_axi_rready  => s_axi_rready,
      reg_addr_o    => reg_addr,
      reg_wr_o      => reg_wr,
      reg_rd_o      => reg_rd,
      reg_wdata_o   => reg_wdata,
      reg_rdata_i   => reg_rdata,
      reg_err_i     => reg_err
    );

  u_regs : entity work.i3c_target_regs
    generic map (
      G_FIFO_LOG2       => G_FIFO_LOG2,
      G_ENABLE_RST      => G_ENABLE_RST,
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
      clk_i        => clk_i,
      rst_n_i      => rst_n,
      reg_addr_i   => reg_addr,
      reg_wr_i     => reg_wr,
      reg_rd_i     => reg_rd,
      reg_wdata_i  => reg_wdata,
      reg_rdata_o  => reg_rdata,
      reg_err_o    => reg_err,
      irq_o        => irq_o,
      rst_periph_o => rst_periph_o,
      rst_chip_o   => rst_chip_o,
      scl_i        => scl_i,
      sda_i        => sda_i,
      sda_o        => sda_o,
      sda_oe       => sda_oe
    );

end architecture rtl;
