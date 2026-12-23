--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_host.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Host bus master. Converts a request record to one AXI4-Lite
--                or APB access.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use work.tb_pkg.all;

entity tb_host is
  generic (
    G_APB : boolean
  );
  port (
    clk     : in  std_logic;
    req     : in  host_req_t;
    rsp     : out host_rsp_t;
    -- AXI4-Lite
    awaddr  : out std_logic_vector(7 downto 0);
    awvalid : out std_logic := '0';
    awready : in  std_logic;
    wdata   : out std_logic_vector(31 downto 0);
    wstrb   : out std_logic_vector(3 downto 0);
    wvalid  : out std_logic := '0';
    wready  : in  std_logic;
    bresp   : in  std_logic_vector(1 downto 0);
    bvalid  : in  std_logic;
    bready  : out std_logic := '0';
    araddr  : out std_logic_vector(7 downto 0);
    arvalid : out std_logic := '0';
    arready : in  std_logic;
    rdata   : in  std_logic_vector(31 downto 0);
    rresp   : in  std_logic_vector(1 downto 0);
    rvalid  : in  std_logic;
    rready  : out std_logic := '0';
    -- APB
    paddr   : out std_logic_vector(7 downto 0);
    psel    : out std_logic := '0';
    penable : out std_logic := '0';
    pwrite  : out std_logic := '0';
    pwdata  : out std_logic_vector(31 downto 0);
    pready  : in  std_logic;
    prdata  : in  std_logic_vector(31 downto 0);
    pslverr : in  std_logic
  );
end entity tb_host;

architecture sim of tb_host is
begin
  p_main : process
    variable skew : natural := 0;
  begin
    rsp <= ((others => '0'), '0', '0');
    awaddr <= (others => '0');
    araddr <= (others => '0');
    wdata <= (others => '0');
    wstrb <= "1111";
    paddr <= (others => '0');
    pwdata <= (others => '0');
    loop
      wait until rising_edge(clk) and (req.wr = '1' or req.rd = '1');
      if G_APB then
        paddr <= req.addr;
        pwdata <= req.wdata;
        pwrite <= req.wr;
        psel <= '1';
        wait until rising_edge(clk);
        penable <= '1';
        wait until rising_edge(clk) and pready = '1';
        rsp.rdata <= prdata;
        rsp.err <= pslverr;
        psel <= '0';
        penable <= '0';
      elsif req.wr = '1' then
        -- Vary which channel comes first and how late the response is taken
        skew := (skew + 1) mod 4;
        awaddr <= req.addr;
        wdata <= req.wdata;
        wstrb <= req.strb;
        if skew = 1 then
          awvalid <= '1';
          wait until rising_edge(clk);
          wait until rising_edge(clk);
        elsif skew = 2 then
          wvalid <= '1';
          wait until rising_edge(clk);
          wait until rising_edge(clk);
        end if;
        awvalid <= '1';
        wvalid <= '1';
        wait until rising_edge(clk) and awready = '1' and wready = '1';
        awvalid <= '0';
        wvalid <= '0';
        if skew = 3 then
          wait until rising_edge(clk);
          wait until rising_edge(clk);
        end if;
        bready <= '1';
        wait until rising_edge(clk) and bvalid = '1';
        bready <= '0';
        rsp.err <= bresp(1);
      else
        skew := (skew + 1) mod 4;
        araddr <= req.addr;
        arvalid <= '1';
        wait until rising_edge(clk) and arready = '1';
        arvalid <= '0';
        if skew = 3 then
          wait until rising_edge(clk);
          wait until rising_edge(clk);
        end if;
        rready <= '1';
        wait until rising_edge(clk) and rvalid = '1';
        rready <= '0';
        rsp.rdata <= rdata;
        rsp.err <= rresp(1);
      end if;
      rsp.done <= '1';
      wait until rising_edge(clk);
      rsp.done <= '0';
    end loop;
  end process p_main;
end architecture sim;
