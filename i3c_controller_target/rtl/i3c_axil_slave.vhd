--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_axil_slave.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-300, 302, 303
-- Description  : AXI4-Lite slave that converts bus accesses to single-cycle
--                register accesses.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity i3c_axil_slave is
  port (
    clk_i         : in  std_logic;
    rst_n_i       : in  std_logic;
    -- AXI4-Lite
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
    -- Register port: one access per clock, combinational answer
    reg_addr_o    : out std_logic_vector(7 downto 0);
    reg_wr_o      : out std_logic;
    reg_rd_o      : out std_logic;
    reg_wdata_o   : out std_logic_vector(31 downto 0);
    reg_rdata_i   : in  std_logic_vector(31 downto 0);
    reg_err_i     : in  std_logic
  );
end entity i3c_axil_slave;

architecture rtl of i3c_axil_slave is
  constant C_OKAY   : std_logic_vector(1 downto 0) := "00";
  constant C_SLVERR : std_logic_vector(1 downto 0) := "10";
  signal bvalid_q, rvalid_q : std_logic;
  signal wr_go, rd_go       : std_logic;
  signal strb_ok            : std_logic;
begin

  -- Address and data are taken together; a write has priority over a read.
  wr_go <= s_axi_awvalid and s_axi_wvalid and not bvalid_q;
  rd_go <= s_axi_arvalid and not rvalid_q and not wr_go;

  strb_ok <= s_axi_wstrb(0) and s_axi_wstrb(1) and s_axi_wstrb(2) and s_axi_wstrb(3);

  s_axi_awready <= wr_go;
  s_axi_wready  <= wr_go;
  s_axi_arready <= rd_go;

  reg_addr_o  <= s_axi_awaddr when wr_go = '1' else s_axi_araddr;
  reg_wdata_o <= s_axi_wdata;
  reg_wr_o    <= wr_go and strb_ok;
  reg_rd_o    <= rd_go;

  p_resp : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      bvalid_q    <= '0';
      rvalid_q    <= '0';
      s_axi_bresp <= C_OKAY;
      s_axi_rresp <= C_OKAY;
      s_axi_rdata <= (others => '0');
    elsif rising_edge(clk_i) then
      if wr_go = '1' then
        bvalid_q    <= '1';
        s_axi_bresp <= C_OKAY;
        if reg_err_i = '1' or strb_ok = '0' then
          s_axi_bresp <= C_SLVERR;
        end if;
      elsif s_axi_bready = '1' then
        bvalid_q <= '0';
      end if;
      if rd_go = '1' then
        rvalid_q    <= '1';
        s_axi_rdata <= reg_rdata_i;
        s_axi_rresp <= C_OKAY;
        if reg_err_i = '1' then
          s_axi_rresp <= C_SLVERR;
        end if;
      elsif s_axi_rready = '1' then
        rvalid_q <= '0';
      end if;
    end if;
  end process p_resp;

  s_axi_bvalid <= bvalid_q;
  s_axi_rvalid <= rvalid_q;

end architecture rtl;
