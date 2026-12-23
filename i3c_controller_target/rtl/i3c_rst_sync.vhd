--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_rst_sync.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-001, 002, 003
-- Description  : Reset synchronizer. The reset is asserted asynchronously
--                and released in step with the clock.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity i3c_rst_sync is
  generic (
    G_STAGES : integer range 2 to 4 := 2
  );
  port (
    clk_i   : in  std_logic;
    rst_n_i : in  std_logic;  -- raw reset, active low, any phase
    rst_n_o : out std_logic   -- asynchronous assertion, synchronous release
  );
end entity i3c_rst_sync;

architecture rtl of i3c_rst_sync is
  signal sync_q : std_logic_vector(G_STAGES-1 downto 0);
  attribute async_reg : string;
  attribute async_reg of sync_q : signal is "true";
begin

  p_sync : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      sync_q <= (others => '0');
    elsif rising_edge(clk_i) then
      sync_q <= sync_q(G_STAGES-2 downto 0) & '1';
    end if;
  end process p_sync;

  rst_n_o <= sync_q(G_STAGES-1);

end architecture rtl;
