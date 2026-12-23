--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_target_ccc.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-120, 122-126, 130-139, 159
-- Description  : Target state that is set and read by Common Command Codes:
--                dynamic address, length limits, event enables, activity
--                state and reset action.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_target_ccc is
  generic (
    G_PID          : std_logic_vector(47 downto 0) := x"000000000000";
    G_BCR          : std_logic_vector(7 downto 0)  := x"07";
    G_DCR          : std_logic_vector(7 downto 0)  := x"00";
    G_MWL          : natural range 0 to 65535 := 256;
    G_MRL          : natural range 0 to 65535 := 256;
    G_IBI_MAX      : natural range 0 to 255 := 0;
    G_MXDS_WR      : std_logic_vector(7 downto 0) := x"00";
    G_MXDS_RD      : std_logic_vector(7 downto 0) := x"38";
    G_RST_T_PERIPH : std_logic_vector(7 downto 0) := x"01";
    G_RST_T_CHIP   : std_logic_vector(7 downto 0) := x"01"
  );
  port (
    clk_i         : in  std_logic;
    rst_n_i       : in  std_logic;
    -- Command context from the protocol engine
    code_i        : in  std_logic_vector(7 downto 0);
    db_i          : in  std_logic_vector(7 downto 0);   -- defining byte
    db_vld_i      : in  std_logic;                      -- a defining byte was received
    bcast_i       : in  std_logic;                      -- pulse: broadcast code accepted
    dir_wr_i      : in  std_logic;                      -- pulse: direct write segment acknowledged
    wr_i          : in  std_logic;                      -- pulse: payload byte accepted
    wr_idx_i      : in  std_logic_vector(2 downto 0);
    wr_data_i     : in  std_logic_vector(7 downto 0);
    rd_idx_i      : in  std_logic_vector(2 downto 0);
    rd_data_o     : out std_logic_vector(7 downto 0);
    rd_last_o     : out std_logic;
    sup_rd_o      : out std_logic;                      -- code_i is a supported direct GET
    sup_wr_o      : out std_logic;                      -- code_i is a supported direct SET
    rd_done_i     : in  std_logic;                      -- pulse: direct GET fully returned
    daa_set_i     : in  std_logic;                      -- pulse: ENTDAA address accepted
    daa_addr_i    : in  std_logic_vector(6 downto 0);
    start_i       : in  std_logic;                      -- pulse: START (not repeated)
    trst_i        : in  std_logic;                      -- pulse: Target Reset Pattern
    perr_i        : in  std_logic;                      -- pulse: protocol error seen
    sa_i          : in  std_logic_vector(6 downto 0);
    pend_int_i    : in  std_logic_vector(3 downto 0);
    status_msb_i  : in  std_logic_vector(7 downto 0);
    -- Configuration state
    da_o          : out std_logic_vector(6 downto 0);
    da_vld_o      : out std_logic;
    mwl_o         : out std_logic_vector(15 downto 0);
    mrl_o         : out std_logic_vector(15 downto 0);
    ibi_max_o     : out std_logic_vector(7 downto 0);
    en_ibi_o      : out std_logic;
    en_hj_o       : out std_logic;
    act_state_o   : out std_logic_vector(1 downto 0);
    perr_o        : out std_logic;
    rst_periph_o  : out std_logic;
    rst_chip_o    : out std_logic
  );
end entity i3c_target_ccc;

architecture rtl of i3c_target_ccc is

  constant C_MWL     : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(G_MWL, 16));
  constant C_MRL     : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(G_MRL, 16));
  constant C_IBI_MAX : std_logic_vector(7 downto 0)  := std_logic_vector(to_unsigned(G_IBI_MAX, 8));

  -- Reset action selected by RSTACT
  constant C_RA_NONE   : std_logic_vector(1 downto 0) := "00";
  constant C_RA_PERIPH : std_logic_vector(1 downto 0) := "01";
  constant C_RA_CHIP   : std_logic_vector(1 downto 0) := "10";

  signal da_q        : std_logic_vector(6 downto 0);
  signal da_vld_q    : std_logic;
  signal mwl_q       : std_logic_vector(15 downto 0);
  signal mrl_q       : std_logic_vector(15 downto 0);
  signal ibi_max_q   : std_logic_vector(7 downto 0);
  signal msb_q       : std_logic_vector(7 downto 0);
  signal en_ibi_q    : std_logic;
  signal en_hj_q     : std_logic;
  signal act_q       : std_logic_vector(1 downto 0);
  signal perr_q      : std_logic;
  signal ra_q        : std_logic_vector(1 downto 0);
  signal ra_vld_q    : std_logic;
  signal escalate_q  : std_logic;
  signal chip_q      : std_logic;
  signal periph_q    : std_logic;

begin

  p_cfg : process (clk_i, rst_n_i)
    variable v_ra     : std_logic_vector(1 downto 0);
    variable v_ra_set : std_logic;
    variable v_ra_db  : std_logic_vector(7 downto 0);
  begin
    if rst_n_i = '0' then
      da_q       <= (others => '0');
      da_vld_q   <= '0';
      mwl_q      <= C_MWL;
      mrl_q      <= C_MRL;
      ibi_max_q  <= C_IBI_MAX;
      msb_q      <= (others => '0');
      en_ibi_q   <= '1';
      en_hj_q    <= '1';
      act_q      <= "00";
      perr_q     <= '0';
      ra_q       <= C_RA_NONE;
      ra_vld_q   <= '0';
      escalate_q <= '0';
      chip_q     <= '0';
      periph_q   <= '0';
    elsif rising_edge(clk_i) then
      chip_q   <= '0';
      periph_q <= '0';
      v_ra_set := '0';
      v_ra_db  := db_i;

      -- Codes that act without a payload
      if bcast_i = '1' or dir_wr_i = '1' then
        case code_i is
          when C_CCC_ENTAS0_B | C_CCC_ENTAS0_D => act_q <= "00";
          when C_CCC_ENTAS1_B | C_CCC_ENTAS1_D => act_q <= "01";
          when C_CCC_ENTAS2_B | C_CCC_ENTAS2_D => act_q <= "10";
          when C_CCC_ENTAS3_B | C_CCC_ENTAS3_D => act_q <= "11";
          when C_CCC_RSTDAA_B =>
            da_q     <= (others => '0');
            da_vld_q <= '0';
          when C_CCC_SETAASA_B =>
            if da_vld_q = '0' and is_valid_da(sa_i) = '1' then
              da_q     <= sa_i;
              da_vld_q <= '1';
            end if;
          when C_CCC_RSTACT_D =>
            v_ra_set := db_vld_i;
          when others =>
            null;
        end case;
      end if;

      -- Codes with a payload
      if wr_i = '1' then
        case code_i is
          when C_CCC_ENEC_B | C_CCC_ENEC_D =>
            if wr_idx_i = "000" then
              en_ibi_q <= en_ibi_q or wr_data_i(0);
              en_hj_q  <= en_hj_q or wr_data_i(3);
            end if;
          when C_CCC_DISEC_B | C_CCC_DISEC_D =>
            if wr_idx_i = "000" then
              en_ibi_q <= en_ibi_q and not wr_data_i(0);
              en_hj_q  <= en_hj_q and not wr_data_i(3);
            end if;
          when C_CCC_SETMWL_B | C_CCC_SETMWL_D =>
            if wr_idx_i = "000" then
              msb_q <= wr_data_i;
            elsif wr_idx_i = "001" then
              mwl_q <= msb_q & wr_data_i;
            end if;
          when C_CCC_SETMRL_B | C_CCC_SETMRL_D =>
            if wr_idx_i = "000" then
              msb_q <= wr_data_i;
            elsif wr_idx_i = "001" then
              mrl_q <= msb_q & wr_data_i;
            elsif wr_idx_i = "010" and G_BCR(2) = '1' then
              ibi_max_q <= wr_data_i;
            end if;
          when C_CCC_SETDASA_D =>
            if wr_idx_i = "000" and da_vld_q = '0'
               and is_valid_da(wr_data_i(7 downto 1)) = '1' then
              da_q     <= wr_data_i(7 downto 1);
              da_vld_q <= '1';
            end if;
          when C_CCC_SETNEWDA_D =>
            if wr_idx_i = "000" and da_vld_q = '1'
               and is_valid_da(wr_data_i(7 downto 1)) = '1' then
              da_q <= wr_data_i(7 downto 1);
            end if;
          when C_CCC_RSTACT_B =>
            if wr_idx_i = "000" then
              v_ra_set := '1';
              v_ra_db  := wr_data_i;
            end if;
          when others =>
            null;
        end case;
      end if;

      if daa_set_i = '1' then
        da_q     <= daa_addr_i;
        da_vld_q <= '1';
      end if;

      -- Protocol error flag, reported and cleared by GETSTATUS
      if perr_i = '1' then
        perr_q <= '1';
      elsif rd_done_i = '1' and code_i = C_CCC_GETSTAT_D then
        perr_q <= '0';
      end if;

      -- Target Reset
      if rd_done_i = '1' and code_i = C_CCC_GETSTAT_D then
        escalate_q <= '0';
      end if;
      if start_i = '1' then
        ra_vld_q <= '0';
      end if;
      if v_ra_set = '1' then
        escalate_q <= '0';
        ra_vld_q   <= '1';
        case v_ra_db is
          when x"00"  => ra_q <= C_RA_NONE;
          when x"01"  => ra_q <= C_RA_PERIPH;
          when x"02"  => ra_q <= C_RA_CHIP;
          when others => ra_vld_q <= '0';
        end case;
      end if;
      if trst_i = '1' then
        v_ra := ra_q;
        if ra_vld_q = '0' then
          -- Without RSTACT: peripheral reset first, whole target the next time
          if escalate_q = '1' then
            v_ra := C_RA_CHIP;
          else
            v_ra := C_RA_PERIPH;
          end if;
          escalate_q <= not escalate_q;
        end if;
        ra_vld_q <= '0';
        if v_ra = C_RA_CHIP then
          chip_q <= '1';
        elsif v_ra = C_RA_PERIPH then
          periph_q <= '1';
        end if;
      end if;

      -- A whole-target reset restores every power-on value
      if chip_q = '1' then
        da_q      <= (others => '0');
        da_vld_q  <= '0';
        mwl_q     <= C_MWL;
        mrl_q     <= C_MRL;
        ibi_max_q <= C_IBI_MAX;
        en_ibi_q  <= '1';
        en_hj_q   <= '1';
        act_q     <= "00";
        perr_q    <= '0';
      end if;
    end if;
  end process p_cfg;

  -- Direct GET data ------------------------------------------------------------
  p_get : process (code_i, db_i, db_vld_i, rd_idx_i, mwl_q, mrl_q, ibi_max_q, perr_q, act_q,
                   pend_int_i, status_msb_i)
    variable v_idx : integer range 0 to 7;
  begin
    v_idx     := to_integer(unsigned(rd_idx_i));
    rd_data_o <= x"00";
    rd_last_o <= '1';
    sup_rd_o  <= '0';
    sup_wr_o  <= '0';
    case code_i is
      when C_CCC_ENEC_D | C_CCC_DISEC_D | C_CCC_ENTAS0_D | C_CCC_ENTAS1_D | C_CCC_ENTAS2_D
         | C_CCC_ENTAS3_D | C_CCC_SETDASA_D | C_CCC_SETNEWDA_D | C_CCC_SETMWL_D
         | C_CCC_SETMRL_D =>
        sup_wr_o <= not db_vld_i;
      when C_CCC_GETMWL_D =>
        sup_rd_o  <= not db_vld_i;
        rd_last_o <= to_sl(v_idx >= 1);
        if v_idx = 0 then
          rd_data_o <= mwl_q(15 downto 8);
        else
          rd_data_o <= mwl_q(7 downto 0);
        end if;
      when C_CCC_GETMRL_D =>
        sup_rd_o <= not db_vld_i;
        if v_idx = 0 then
          rd_data_o <= mrl_q(15 downto 8);
        elsif v_idx = 1 then
          rd_data_o <= mrl_q(7 downto 0);
        else
          rd_data_o <= ibi_max_q;
        end if;
        if G_BCR(2) = '1' then
          rd_last_o <= to_sl(v_idx >= 2);
        else
          rd_last_o <= to_sl(v_idx >= 1);
        end if;
      when C_CCC_GETPID_D =>
        sup_rd_o  <= not db_vld_i;
        rd_last_o <= to_sl(v_idx >= 5);
        case v_idx is
          when 0      => rd_data_o <= G_PID(47 downto 40);
          when 1      => rd_data_o <= G_PID(39 downto 32);
          when 2      => rd_data_o <= G_PID(31 downto 24);
          when 3      => rd_data_o <= G_PID(23 downto 16);
          when 4      => rd_data_o <= G_PID(15 downto 8);
          when others => rd_data_o <= G_PID(7 downto 0);
        end case;
      when C_CCC_GETBCR_D =>
        sup_rd_o  <= not db_vld_i;
        rd_data_o <= G_BCR;
      when C_CCC_GETDCR_D =>
        sup_rd_o  <= not db_vld_i;
        rd_data_o <= G_DCR;
      when C_CCC_GETSTAT_D =>
        sup_rd_o  <= not db_vld_i;
        rd_last_o <= to_sl(v_idx >= 1);
        if v_idx = 0 then
          rd_data_o <= status_msb_i;
        else
          rd_data_o <= act_q & perr_q & '0' & pend_int_i;
        end if;
      when C_CCC_GETMXDS_D =>
        sup_rd_o  <= G_BCR(0) and not db_vld_i;
        rd_last_o <= to_sl(v_idx >= 1);
        if v_idx = 0 then
          rd_data_o <= G_MXDS_WR;
        else
          rd_data_o <= G_MXDS_RD;
        end if;
      when C_CCC_GETCAPS_D =>
        -- No HDR mode, I3C v1.1, no group address, no optional feature
        sup_rd_o  <= not db_vld_i;
        rd_last_o <= to_sl(v_idx >= 2);
        if v_idx = 1 then
          rd_data_o <= x"01";
        end if;
      when C_CCC_RSTACT_D =>
        sup_wr_o <= db_vld_i and not db_i(7);
        sup_rd_o <= db_vld_i and to_sl(db_i = x"81" or db_i = x"82");
        if db_i(0) = '1' then
          rd_data_o <= G_RST_T_PERIPH;
        else
          rd_data_o <= G_RST_T_CHIP;
        end if;
      when others =>
        null;
    end case;
  end process p_get;

  da_o         <= da_q;
  da_vld_o     <= da_vld_q;
  mwl_o        <= mwl_q;
  mrl_o        <= mrl_q;
  ibi_max_o    <= ibi_max_q;
  en_ibi_o     <= en_ibi_q;
  en_hj_o      <= en_hj_q;
  act_state_o  <= act_q;
  perr_o       <= perr_q;
  rst_periph_o <= periph_q;
  rst_chip_o   <= chip_q;

end architecture rtl;
