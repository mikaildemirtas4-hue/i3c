--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_controller_axil.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-003, 006, 007, 300
-- Description  : Top level of the I3C controller with AXI4-Lite host
--                interface.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity i3c_controller_axil is
  generic (
    G_CLK_KHZ     : positive := 200000;                -- clk_i frequency in kHz
    G_SYNC_STAGES : integer range 2 to 4 := 2;
    G_FIFO_LOG2   : integer range 2 to 12 := 4;        -- TX and RX depth = 2**G_FIFO_LOG2
    G_CMD_LOG2    : integer range 1 to 8 := 3;         -- command and response depth
    G_IBI_LOG2    : integer range 2 to 8 := 4;         -- IBI word depth
    G_DAA_LOG2    : integer range 1 to 7 := 3          -- ENTDAA result depth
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
    -- Bus pads: driven to sda_o while sda_oe = '1', high impedance otherwise
    scl_i         : in  std_logic;
    scl_o         : out std_logic;
    scl_oe        : out std_logic;
    sda_i         : in  std_logic;
    sda_o         : out std_logic;
    sda_oe        : out std_logic
  );
end entity i3c_controller_axil;

architecture rtl of i3c_controller_axil is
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

  u_regs : entity work.i3c_controller_regs
    generic map (
      G_CLK_KHZ     => G_CLK_KHZ,
      G_SYNC_STAGES => G_SYNC_STAGES,
      G_FIFO_LOG2   => G_FIFO_LOG2,
      G_CMD_LOG2    => G_CMD_LOG2,
      G_IBI_LOG2    => G_IBI_LOG2,
      G_DAA_LOG2    => G_DAA_LOG2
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
      scl_i        => scl_i,
      scl_o        => scl_o,
      scl_oe       => scl_oe,
      sda_i        => sda_i,
      sda_o        => sda_o,
      sda_oe       => sda_oe
    );

end architecture rtl;
