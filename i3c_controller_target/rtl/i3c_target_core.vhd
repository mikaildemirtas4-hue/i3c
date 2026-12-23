--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_target_core.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-002, 005, 008, 009, 100-113, 120, 121, 126,
--                139-146, 150-158, 160, 309, 400, 405
-- Description  : Target protocol engine. Handles private and legacy I2C
--                transfers, CCCs, ENTDAA, In-Band Interrupt, Hot-Join and
--                error recovery. Data is exchanged with the host logic
--                through stream ports.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_target_core is
  generic (
    G_CLK_KHZ         : positive := 200000;            -- clk_i frequency in kHz
    G_SYNC_STAGES     : integer range 2 to 4 := 2;
    G_FILTER_NS       : natural  := 50;                -- I2C spike filter, 0 = none
    G_STATIC_ADDR     : std_logic_vector(6 downto 0)  := "1101000"; -- 0 = none
    G_PID             : std_logic_vector(47 downto 0) := x"000000000000";
    G_BCR             : std_logic_vector(7 downto 0)  := x"07";
    G_DCR             : std_logic_vector(7 downto 0)  := x"00";
    G_MWL             : natural range 0 to 65535 := 256; -- 0 = no limit
    G_MRL             : natural range 0 to 65535 := 256; -- 0 = no limit
    G_IBI_PAYLOAD_MAX : natural range 0 to 254 := 4;   -- bytes after the MDB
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
    clk_i          : in  std_logic;
    rst_n_i        : in  std_logic;                    -- async assert, sync release
    enable_i       : in  std_logic;
    -- Bus pads
    scl_i          : in  std_logic;
    sda_i          : in  std_logic;
    sda_o          : out std_logic;
    sda_oe         : out std_logic;
    -- Write data received from the bus
    rx_data_o      : out std_logic_vector(7 downto 0);
    rx_valid_o     : out std_logic;                    -- one clock per byte
    rx_ready_i     : in  std_logic;                    -- '0': NACK address / drop byte
    rx_end_o       : out std_logic;                    -- end of a private write
    rx_err_o       : out std_logic;                    -- with rx_end_o: message damaged
    -- Read data to the bus
    tx_data_i      : in  std_logic_vector(7 downto 0);
    tx_last_i      : in  std_logic;
    tx_valid_i     : in  std_logic;
    tx_ready_o     : out std_logic;                    -- one clock: byte consumed
    tx_end_o       : out std_logic;                    -- end of a private read
    -- In-Band Interrupt and Hot-Join
    ibi_req_i      : in  std_logic;                    -- hold until ibi_done_o
    ibi_mdb_i      : in  std_logic_vector(7 downto 0);
    ibi_len_i      : in  std_logic_vector(7 downto 0); -- payload bytes after the MDB
    ibi_payload_i  : in  std_logic_vector(8*max2(G_IBI_PAYLOAD_MAX, 1)-1 downto 0); -- byte 0 = LSB
    ibi_done_o     : out std_logic;
    hj_req_i       : in  std_logic;                    -- hold until hj_done_o
    hj_done_o      : out std_logic;
    req_ack_o      : out std_logic;                    -- with *_done_o: controller accepted
    -- GETSTATUS content
    pend_int_i     : in  std_logic_vector(3 downto 0);
    status_msb_i   : in  std_logic_vector(7 downto 0);
    -- Status
    da_o           : out std_logic_vector(6 downto 0);
    da_vld_o       : out std_logic;
    mwl_o          : out std_logic_vector(15 downto 0);
    mrl_o          : out std_logic_vector(15 downto 0);
    en_ibi_o       : out std_logic;
    en_hj_o        : out std_logic;
    act_state_o    : out std_logic_vector(1 downto 0);
    busy_o         : out std_logic;
    te_err_o       : out std_logic_vector(6 downto 0); -- pulses TE6..TE0
    stall_err_o    : out std_logic;                    -- pulse: SCL stopped while driving
    rx_ovf_o       : out std_logic;                    -- pulse: write byte dropped
    fsm_err_o      : out std_logic;                    -- pulse: illegal state recovered
    rst_periph_o   : out std_logic;                    -- pulse: peripheral reset request
    rst_chip_o     : out std_logic                     -- pulse: whole-target reset request
  );
end entity i3c_target_core;

architecture rtl of i3c_target_core is

  -- State codes carry an odd parity bit (Hamming distance 2). A single upset
  -- always leads to an illegal code, which is detected and recovered.
  subtype state_t is std_logic_vector(5 downto 0);
  constant ST_IDLE     : state_t := "000001";
  constant ST_ADDR     : state_t := "000010";
  constant ST_ADDR_ACK : state_t := "000100";
  constant ST_CCC_CODE : state_t := "000111";
  constant ST_CCC_DATA : state_t := "001000";
  constant ST_WDATA    : state_t := "001011";
  constant ST_WACK     : state_t := "001101";
  constant ST_RDATA    : state_t := "001110";
  constant ST_RT       : state_t := "010000";
  constant ST_RACK     : state_t := "010011";
  constant ST_DAA_ID   : state_t := "010101";
  constant ST_DAA_ADDR : state_t := "010110";
  constant ST_DAA_ACK  : state_t := "011001";
  constant ST_IBI_ACK  : state_t := "011010";
  constant ST_WAIT     : state_t := "011100";
  constant ST_HDR_WAIT : state_t := "011111";

  -- What an acknowledged header leads to
  subtype kind_t is std_logic_vector(2 downto 0);
  constant K_BCAST : kind_t := "000";  -- 7'h7E/W
  constant K_WR    : kind_t := "001";  -- I3C private write
  constant K_RD    : kind_t := "010";  -- I3C private read
  constant K_CWR   : kind_t := "011";  -- direct CCC, write segment
  constant K_CRD   : kind_t := "100";  -- direct CCC, read segment
  constant K_DAA   : kind_t := "101";  -- 7'h7E/R during ENTDAA
  constant K_I2CW  : kind_t := "110";
  constant K_I2CR  : kind_t := "111";

  signal state_q    : state_t;
  attribute fsm_encoding : string;
  attribute syn_preserve : boolean;
  attribute fsm_encoding of state_q : signal is "none";
  attribute syn_preserve of state_q : signal is true;
  signal kind_q     : kind_t;
  signal bit_q      : unsigned(5 downto 0);
  signal sh_q       : std_logic_vector(7 downto 0);
  signal id_q       : std_logic_vector(63 downto 0);
  signal arb_sh_q   : std_logic_vector(7 downto 0);
  signal arb_q      : std_logic;   -- request header still winning
  signal arb_hj_q   : std_logic;   -- the request is a Hot-Join
  signal seen_q     : std_logic;   -- ninth SCL high phase has begun
  signal ack_q      : std_logic;
  signal sampled_q  : std_logic;
  signal free_q     : std_logic;   -- a START now is a real START, not a repeated one
  signal daa_q      : std_logic;   -- ENTDAA in progress
  signal ccc_q      : std_logic;   -- direct CCC in progress
  signal code_q     : std_logic_vector(7 downto 0);
  signal db_q       : std_logic_vector(7 downto 0);
  signal db_vld_q   : std_logic;
  signal idx_q      : unsigned(2 downto 0);
  signal cnt_q      : unsigned(15 downto 0);
  signal last_q     : std_logic;
  signal hdr_err_q  : std_logic;   -- HDR wait entered because of TE0/TE1
  signal filt_en_q  : std_logic;
  signal oe_q, do_q : std_logic;
  signal wr_open_q  : std_logic;   -- private write in progress
  signal wr_err_q   : std_logic;
  signal rd_open_q  : std_logic;   -- private read in progress
  signal pp_q       : std_logic;   -- SDA carries our push-pull data

  signal scl, sda, scl_rise, scl_fall, start, stop : std_logic;
  signal exit_det, trst, avail, quiet60, idle, stall : std_logic;

  signal c_bcast_q, c_dirwr_q, c_wr_q, c_rddone_q : std_logic;
  signal c_wridx_q                                : std_logic_vector(2 downto 0);
  signal c_wrdata_q                               : std_logic_vector(7 downto 0);
  signal c_rd_data                                : std_logic_vector(7 downto 0);
  signal c_rd_last, c_sup_rd, c_sup_wr            : std_logic;
  signal daa_set_q, c_start_q                     : std_logic;
  signal da                                       : std_logic_vector(6 downto 0);
  signal da_vld, en_ibi, en_hj                    : std_logic;
  signal mwl, mrl                                 : std_logic_vector(15 downto 0);
  signal ibi_max                                  : std_logic_vector(7 downto 0);
  signal perr, chip_rst                           : std_logic;
  signal te_q                                     : std_logic_vector(6 downto 0);
  signal ibi_ok, hj_ok                            : std_logic;
  signal ibi_byte_q                               : std_logic_vector(7 downto 0);
  signal ibi_more_q                               : std_logic;
  signal rd_byte                                  : std_logic_vector(7 downto 0);
  signal rd_more                                  : std_logic;
  signal ibi_rd_q                                 : std_logic;  -- the read data is IBI payload
  signal mwl_full_q, mrl_full_q                   : std_logic;

begin

  u_mon : entity work.i3c_bus_mon
    generic map (
      G_CLK_KHZ     => G_CLK_KHZ,
      G_SYNC_STAGES => G_SYNC_STAGES,
      G_FILTER_NS   => G_FILTER_NS
    )
    port map (
      clk_i      => clk_i,
      rst_n_i    => rst_n_i,
      scl_i      => scl_i,
      sda_i      => sda_i,
      filt_en_i  => filt_en_q,
      scl_o      => scl,
      sda_o      => sda,
      scl_rise_o => scl_rise,
      scl_fall_o => scl_fall,
      start_o    => start,
      stop_o     => stop,
      exit_o     => exit_det,
      trst_o     => trst,
      avail_o    => avail,
      quiet60_o  => quiet60,
      idle_o     => idle,
      stall_o    => stall
    );

  perr <= te_q(6) or te_q(5) or te_q(4) or te_q(3) or te_q(2) or te_q(1) or te_q(0);

  u_ccc : entity work.i3c_target_ccc
    generic map (
      G_PID          => G_PID,
      G_BCR          => G_BCR,
      G_DCR          => G_DCR,
      G_MWL          => G_MWL,
      G_MRL          => G_MRL,
      G_IBI_MAX      => G_IBI_PAYLOAD_MAX + 1,
      G_MXDS_WR      => G_MXDS_WR,
      G_MXDS_RD      => G_MXDS_RD,
      G_RST_T_PERIPH => G_RST_T_PERIPH,
      G_RST_T_CHIP   => G_RST_T_CHIP
    )
    port map (
      clk_i        => clk_i,
      rst_n_i      => rst_n_i,
      code_i       => code_q,
      db_i         => db_q,
      db_vld_i     => db_vld_q,
      bcast_i      => c_bcast_q,
      dir_wr_i     => c_dirwr_q,
      wr_i         => c_wr_q,
      wr_idx_i     => c_wridx_q,
      wr_data_i    => c_wrdata_q,
      rd_idx_i     => std_logic_vector(idx_q),
      rd_data_o    => c_rd_data,
      rd_last_o    => c_rd_last,
      sup_rd_o     => c_sup_rd,
      sup_wr_o     => c_sup_wr,
      rd_done_i    => c_rddone_q,
      daa_set_i    => daa_set_q,
      daa_addr_i   => sh_q(7 downto 1),
      start_i      => c_start_q,
      trst_i       => trst,
      perr_i       => perr,
      sa_i         => G_STATIC_ADDR,
      pend_int_i   => pend_int_i,
      status_msb_i => status_msb_i,
      da_o         => da,
      da_vld_o     => da_vld,
      mwl_o        => mwl,
      mrl_o        => mrl,
      ibi_max_o    => ibi_max,
      en_ibi_o     => en_ibi,
      en_hj_o      => en_hj,
      act_state_o  => act_state_o,
      perr_o       => open,
      rst_periph_o => rst_periph_o,
      rst_chip_o   => chip_rst
    );

  -- Request qualification -------------------------------------------------------
  ibi_ok <= ibi_req_i and da_vld and en_ibi and G_BCR(1);
  hj_ok  <= hj_req_i and en_hj and not da_vld and to_sl(G_HJ_EN);

  -- Read data selection ----------------------------------------------------------
  -- cnt_q changes once per byte, so its decodes can be registered: they are
  -- valid one clock later and used a byte later.
  p_limits : process (clk_i, rst_n_i)
    variable v_byte : std_logic_vector(7 downto 0);
  begin
    if rst_n_i = '0' then
      ibi_byte_q <= (others => '0');
      ibi_more_q <= '0';
      mwl_full_q <= '0';
      mrl_full_q <= '0';
    elsif rising_edge(clk_i) then
      v_byte := ibi_mdb_i;
      for i in 0 to max2(G_IBI_PAYLOAD_MAX, 1)-1 loop
        if cnt_q = i + 1 then
          v_byte := ibi_payload_i(8*i+7 downto 8*i);
        end if;
      end loop;
      ibi_byte_q <= v_byte;
      -- cnt_q counts the bytes already loaded, MDB included
      ibi_more_q <= to_sl(cnt_q <= unsigned(ibi_len_i) and cnt_q <= G_IBI_PAYLOAD_MAX
                        and (ibi_max = x"00" or cnt_q < unsigned(ibi_max)));
      mwl_full_q <= to_sl(unsigned(mwl) /= 0 and cnt_q >= unsigned(mwl));
      mrl_full_q <= to_sl(unsigned(mrl) /= 0 and cnt_q >= unsigned(mrl));
    end if;
  end process p_limits;

  rd_byte <= ibi_byte_q when ibi_rd_q = '1' else
             c_rd_data when kind_q = K_CRD else
             tx_data_i when tx_valid_i = '1' else
             x"FF";
  rd_more <= ibi_more_q when ibi_rd_q = '1' else
             not last_q when kind_q = K_CRD else
             tx_valid_i and not last_q and not mrl_full_q;

  -- Protocol engine ---------------------------------------------------------------
  p_fsm : process (clk_i, rst_n_i)
    variable v_hdr  : std_logic_vector(7 downto 0);
    variable v_load : std_logic;
    variable v_rel  : std_logic;
  begin
    if rst_n_i = '0' then
      state_q    <= ST_IDLE;
      kind_q     <= K_BCAST;
      bit_q      <= (others => '0');
      sh_q       <= (others => '0');
      id_q       <= (others => '0');
      arb_sh_q   <= (others => '0');
      arb_q      <= '0';
      arb_hj_q   <= '0';
      seen_q     <= '0';
      ack_q      <= '0';
      sampled_q  <= '1';
      free_q     <= '0';
      daa_q      <= '0';
      ccc_q      <= '0';
      code_q     <= (others => '0');
      db_q       <= (others => '0');
      db_vld_q   <= '0';
      idx_q      <= (others => '0');
      cnt_q      <= (others => '0');
      last_q     <= '0';
      hdr_err_q  <= '0';
      filt_en_q  <= '1';
      oe_q       <= '0';
      do_q       <= '0';
      wr_open_q  <= '0';
      wr_err_q   <= '0';
      rd_open_q  <= '0';
      pp_q       <= '0';
      ibi_rd_q   <= '0';
      c_bcast_q  <= '0';
      c_dirwr_q  <= '0';
      c_wr_q     <= '0';
      c_wridx_q  <= (others => '0');
      c_wrdata_q <= (others => '0');
      c_rddone_q <= '0';
      c_start_q  <= '0';
      daa_set_q  <= '0';
      te_q       <= (others => '0');
      rx_data_o  <= (others => '0');
      rx_valid_o <= '0';
      rx_end_o   <= '0';
      rx_err_o   <= '0';
      tx_ready_o <= '0';
      tx_end_o   <= '0';
      ibi_done_o <= '0';
      hj_done_o  <= '0';
      req_ack_o  <= '0';
      stall_err_o <= '0';
      rx_ovf_o   <= '0';
      fsm_err_o  <= '0';
    elsif rising_edge(clk_i) then
      -- Single-clock pulses
      c_bcast_q   <= '0';
      c_dirwr_q   <= '0';
      c_wr_q      <= '0';
      c_rddone_q  <= '0';
      c_start_q   <= '0';
      daa_set_q   <= '0';
      te_q        <= (others => '0');
      rx_valid_o  <= '0';
      rx_end_o    <= '0';
      rx_err_o    <= '0';
      tx_ready_o  <= '0';
      tx_end_o    <= '0';
      ibi_done_o  <= '0';
      hj_done_o   <= '0';
      req_ack_o   <= '0';
      stall_err_o <= '0';
      rx_ovf_o    <= '0';
      fsm_err_o   <= '0';
      v_load      := '0';
      v_rel       := '0';
      v_hdr       := sh_q(6 downto 0) & sda;

      case state_q is

        ------------------------------------------------------------------ bus free
        when ST_IDLE =>
          oe_q <= '0';
          do_q <= '0';
          if avail = '1' then
            free_q <= '1';
          end if;
          if avail = '1' and (ibi_ok = '1' or (hj_ok = '1' and idle = '1')) then
            oe_q <= '1';                    -- request a START by pulling SDA low
          elsif oe_q = '1' then
            oe_q <= '1';                    -- keep it until the START is seen
          end if;

        ------------------------------------------------------------------ address header
        when ST_ADDR =>
          if scl_fall = '1' then
            -- Request header is sent open drain: only zeros are driven
            oe_q     <= arb_q and not arb_sh_q(7);
            do_q     <= '0';
            arb_sh_q <= arb_sh_q(6 downto 0) & '1';
            sampled_q <= '0';
          elsif scl_rise = '1' and sampled_q = '0' then
            sampled_q <= '1';
            sh_q      <= v_hdr;
            bit_q     <= bit_q + 1;
            if arb_q = '1' and oe_q = '0' and sda = '0' then
              arb_q <= '0';                 -- somebody else sends a lower address
            end if;
            if bit_q = 7 then
              state_q <= ST_ADDR_ACK;
              ack_q   <= '0';
              seen_q  <= '0';
              idx_q   <= (others => '0');
              cnt_q   <= (others => '0');
              if arb_q = '1' and not (oe_q = '0' and sda = '0') then
                state_q <= ST_IBI_ACK;
              elsif v_hdr = C_ADDR_BCAST & '0' and daa_q = '0' then
                ack_q     <= '1';
                kind_q    <= K_BCAST;
                daa_q     <= '0';
                ccc_q     <= '0';
                filt_en_q <= '0';           -- fast I3C traffic follows
              elsif daa_q = '1' then
                kind_q <= K_DAA;
                if v_hdr = C_ADDR_BCAST & '1' then
                  ack_q <= not da_vld;
                else
                  te_q(4) <= '1';
                end if;
              elsif is_te0(v_hdr) = '1' then
                te_q(0)   <= '1';
                hdr_err_q <= '1';
                state_q   <= ST_HDR_WAIT;
              elsif ccc_q = '1' then
                kind_q <= K_CWR;
                if v_hdr(0) = '1' then
                  kind_q <= K_CRD;
                end if;
                if (da_vld = '1' and v_hdr(7 downto 1) = da and code_q /= C_CCC_SETDASA_D)
                   or (da_vld = '0' and v_hdr(7 downto 1) = G_STATIC_ADDR
                       and G_STATIC_ADDR /= "0000000" and code_q = C_CCC_SETDASA_D) then
                  if v_hdr(0) = '1' then
                    ack_q <= c_sup_rd;
                  else
                    ack_q     <= c_sup_wr;
                    c_dirwr_q <= c_sup_wr;
                  end if;
                  -- Supported code, wrong direction
                  te_q(5) <= (v_hdr(0) and c_sup_wr and not c_sup_rd)
                             or (not v_hdr(0) and c_sup_rd and not c_sup_wr);
                end if;
              elsif da_vld = '1' and v_hdr(7 downto 1) = da then
                if v_hdr(0) = '1' then
                  kind_q <= K_RD;
                  ack_q  <= tx_valid_i;
                else
                  kind_q <= K_WR;
                  ack_q  <= rx_ready_i;
                end if;
              elsif da_vld = '0' and v_hdr(7 downto 1) = G_STATIC_ADDR
                    and G_STATIC_ADDR /= "0000000" and G_I2C_EN then
                if v_hdr(0) = '1' then
                  kind_q <= K_I2CR;
                  ack_q  <= tx_valid_i;
                else
                  kind_q <= K_I2CW;
                  ack_q  <= rx_ready_i;
                end if;
              end if;
            end if;
          end if;

        ------------------------------------------------------------------ our ACK or NACK
        when ST_ADDR_ACK =>
          if scl_fall = '1' and seen_q = '0' then
            oe_q <= ack_q;
            do_q <= '0';
          elsif scl_rise = '1' then
            seen_q <= '1';
            -- Hand SDA over during SCL high; the controller holds it low from here
            if kind_q = K_BCAST or kind_q = K_WR or kind_q = K_CWR then
              oe_q <= '0';
            end if;
          elsif scl_fall = '1' then
            oe_q      <= '0';
            bit_q     <= (others => '0');
            sampled_q <= '0';
            wr_err_q  <= '0';
            if ack_q = '0' then
              state_q <= ST_WAIT;
            else
              case kind_q is
                when K_BCAST =>
                  state_q  <= ST_CCC_CODE;
                  db_vld_q <= '0';
                when K_WR | K_I2CW =>
                  state_q   <= ST_WDATA;
                  wr_open_q <= '1';
                when K_CWR =>
                  state_q <= ST_CCC_DATA;
                when K_DAA =>
                  state_q <= ST_DAA_ID;
                  oe_q    <= not G_PID(47);
                  do_q    <= '0';
                  id_q    <= G_PID(46 downto 0) & G_BCR & G_DCR & '1';
                when others =>              -- K_RD, K_CRD, K_I2CR
                  rd_open_q <= not to_sl(kind_q = K_CRD);
                  v_load    := '1';
              end case;
            end if;
          end if;

        ------------------------------------------------------------------ CCC code + T
        when ST_CCC_CODE =>
          if scl_rise = '1' then
            bit_q <= bit_q + 1;
            if bit_q /= 8 then
              sh_q <= v_hdr;
            elsif sda /= odd_par(sh_q) then
              te_q(1)   <= '1';
              hdr_err_q <= '1';
              state_q   <= ST_HDR_WAIT;
            else
              code_q  <= sh_q;
              bit_q   <= (others => '0');
              state_q <= ST_CCC_DATA;
              if sh_q = C_CCC_ENTDAA_B then
                daa_q   <= '1';
                state_q <= ST_WAIT;
              elsif sh_q(7 downto 3) = "00100" then
                hdr_err_q <= '0';           -- ENTHDR0..7: ignore the bus until HDR exit
                state_q   <= ST_HDR_WAIT;
              elsif sh_q(7) = '1' then
                ccc_q <= '1';
              else
                c_bcast_q <= '1';
              end if;
            end if;
          end if;

        ------------------------------------------------------------------ CCC payload + T
        when ST_CCC_DATA =>
          if scl_rise = '1' then
            bit_q <= bit_q + 1;
            if bit_q /= 8 then
              sh_q <= v_hdr;
            else
              bit_q <= (others => '0');
              if sda /= odd_par(sh_q) then
                te_q(2) <= '1';
                ccc_q   <= '0';
                state_q <= ST_WAIT;
              elsif ccc_q = '1' and kind_q = K_BCAST then
                db_q     <= sh_q;           -- defining byte of a direct CCC
                db_vld_q <= '1';
              else
                c_wr_q     <= '1';
                c_wridx_q  <= std_logic_vector(idx_q);
                c_wrdata_q <= sh_q;
                if idx_q /= 7 then
                  idx_q <= idx_q + 1;
                end if;
              end if;
            end if;
          end if;

        ------------------------------------------------------------------ private write data
        when ST_WDATA =>
          if scl_rise = '1' then
            bit_q <= bit_q + 1;
            if bit_q /= 8 then
              sh_q <= v_hdr;
            end if;
            if (bit_q = 7 and kind_q = K_I2CW) or bit_q = 8 then
              bit_q <= (others => '0');
              if kind_q = K_WR and sda /= odd_par(sh_q) then
                te_q(2)  <= '1';
                wr_err_q <= '1';
                state_q  <= ST_WAIT;
              else
                ack_q <= rx_ready_i and not mwl_full_q;
                if rx_ready_i = '1' and mwl_full_q = '0' then
                  rx_valid_o <= '1';
                  if kind_q = K_I2CW then
                    rx_data_o <= v_hdr;
                  else
                    rx_data_o <= sh_q;
                  end if;
                  if cnt_q /= x"FFFF" then
                    cnt_q <= cnt_q + 1;
                  end if;
                else
                  rx_ovf_o <= '1';
                  wr_err_q <= '1';
                end if;
                if kind_q = K_I2CW then
                  state_q <= ST_WACK;
                  seen_q  <= '0';
                end if;
              end if;
            end if;
          end if;

        when ST_WACK =>                     -- legacy I2C acknowledge
          if scl_fall = '1' and seen_q = '0' then
            oe_q <= ack_q;
            do_q <= '0';
          elsif scl_rise = '1' then
            seen_q <= '1';
          elsif scl_fall = '1' then
            oe_q    <= '0';
            state_q <= ST_WDATA;
          end if;

        ------------------------------------------------------------------ read data
        when ST_RDATA =>
          if scl_rise = '1' then
            if G_TE6_EN and pp_q = '1' and sda /= do_q then
              te_q(6) <= '1';
              v_rel   := '1';
            end if;
          elsif scl_fall = '1' then
            bit_q <= bit_q + 1;
            sh_q  <= sh_q(6 downto 0) & '1';
            if bit_q /= 7 then
              do_q <= sh_q(6) and pp_q;
              oe_q <= pp_q or not sh_q(6);
            elsif kind_q = K_I2CR and ibi_rd_q = '0' then
              oe_q    <= '0';
              do_q    <= '0';
              state_q <= ST_RACK;
            else
              oe_q    <= '1';
              do_q    <= rd_more;
              ack_q   <= rd_more;
              state_q <= ST_RT;
            end if;
          end if;

        when ST_RT =>                       -- T bit: '1' offers another byte
          if scl_rise = '1' then
            oe_q <= '0';
          elsif scl_fall = '1' then
            if ack_q = '1' then
              v_load := '1';
            else
              state_q    <= ST_WAIT;
              c_rddone_q <= not ibi_rd_q and to_sl(kind_q = K_CRD);
              ibi_done_o <= ibi_rd_q;
              req_ack_o  <= ibi_rd_q;
              ibi_rd_q   <= '0';
            end if;
          end if;

        when ST_RACK =>                     -- legacy I2C: controller acknowledges
          if scl_rise = '1' then
            ack_q <= not sda;
          elsif scl_fall = '1' then
            if ack_q = '1' then
              v_load := '1';
            else
              state_q <= ST_WAIT;
            end if;
          end if;

        ------------------------------------------------------------------ ENTDAA
        when ST_DAA_ID =>
          if scl_rise = '1' then
            bit_q <= bit_q + 1;
            if oe_q = '0' and sda = '0' then
              state_q <= ST_WAIT;           -- lost; try again after the next 7'h7E/R
            end if;
          elsif scl_fall = '1' then
            id_q <= id_q(62 downto 0) & '1';
            if bit_q = 0 then               -- counter wrapped: all 64 bits are out
              oe_q      <= '0';
              state_q   <= ST_DAA_ADDR;
            else
              oe_q <= not id_q(63);
            end if;
          end if;

        when ST_DAA_ADDR =>
          if scl_rise = '1' then
            sh_q  <= v_hdr;
            bit_q <= bit_q + 1;
            if bit_q = 7 then
              state_q <= ST_DAA_ACK;
              seen_q  <= '0';
              if sda = odd_par(sh_q(6 downto 0)) and is_valid_da(sh_q(6 downto 0)) = '1' then
                ack_q <= '1';
              else
                ack_q   <= '0';
                te_q(3) <= '1';
              end if;
            end if;
          end if;

        when ST_DAA_ACK =>
          if scl_fall = '1' and seen_q = '0' then
            oe_q <= ack_q;
            do_q <= '0';
          elsif scl_rise = '1' then
            seen_q <= '1';
          elsif scl_fall = '1' then
            oe_q      <= '0';
            daa_set_q <= ack_q;
            state_q   <= ST_WAIT;
          end if;

        ------------------------------------------------------------------ IBI / Hot-Join answer
        when ST_IBI_ACK =>
          if scl_fall = '1' and seen_q = '0' then
            oe_q <= '0';
          elsif scl_rise = '1' then
            seen_q <= '1';
            ack_q  <= not sda;
          elsif scl_fall = '1' then
            arb_q   <= '0';
            state_q <= ST_WAIT;
            if arb_hj_q = '1' then
              hj_done_o <= '1';
              req_ack_o <= ack_q;
            elsif ack_q = '1' and G_BCR(2) = '1' then
              ibi_rd_q <= '1';
              v_load   := '1';
            else
              ibi_done_o <= '1';
              req_ack_o  <= ack_q;
            end if;
          end if;

        ------------------------------------------------------------------ not for us
        when ST_WAIT =>
          oe_q <= '0';
          pp_q <= '0';

        when ST_HDR_WAIT =>
          oe_q <= '0';
          if exit_det = '1' then
            state_q <= ST_WAIT;
          elsif G_QUIET_RECOVERY and hdr_err_q = '1' and quiet60 = '1' then
            state_q <= ST_IDLE;
          end if;

        when others =>
          state_q   <= ST_WAIT;             -- illegal code: release the bus, resynchronize
          oe_q      <= '0';
          fsm_err_o <= '1';
      end case;

      -- A device that asks to join knows that this is an I3C bus and must follow
      -- the header of its own request at full speed.
      if hj_ok = '1' then
        filt_en_q <= '0';
      end if;

      -- Load the next read byte and drive its first bit
      if v_load = '1' then
        state_q <= ST_RDATA;
        bit_q   <= (others => '0');
        if (kind_q = K_I2CR and ibi_rd_q = '0' and state_q /= ST_IBI_ACK) then
          pp_q <= '0';
          oe_q <= not rd_byte(7);
          do_q <= '0';
          sh_q <= rd_byte;
        else
          pp_q <= '1';
          oe_q <= '1';
          if state_q = ST_IBI_ACK then
            do_q <= ibi_mdb_i(7);
            sh_q <= ibi_mdb_i;
          else
            do_q <= rd_byte(7);
            sh_q <= rd_byte;
          end if;
        end if;
        if cnt_q /= x"FFFF" then
          cnt_q <= cnt_q + 1;
        end if;
        if state_q = ST_IBI_ACK or ibi_rd_q = '1' then
          last_q <= '0';
        elsif kind_q = K_CRD then
          last_q <= c_rd_last;
          idx_q  <= idx_q + 1;
        else
          last_q     <= tx_last_i;
          tx_ready_o <= tx_valid_i;
        end if;
      end if;

      -- SCL stopped for 100 us while SDA is ours: give the bus back. The START
      -- request in ST_IDLE and ST_ADDR is excluded, the controller may be asleep.
      if stall = '1' and oe_q = '1' and da_vld = '1'
         and state_q /= ST_IDLE and state_q /= ST_ADDR then
        stall_err_o <= '1';
        v_rel       := '1';
      end if;
      if v_rel = '1' then
        oe_q       <= '0';
        state_q    <= ST_WAIT;
        ibi_done_o <= ibi_rd_q;
        ibi_rd_q   <= '0';
      end if;

      -- START, repeated START and STOP override every state except the HDR wait
      if state_q /= ST_HDR_WAIT and (start = '1' or stop = '1') then
        oe_q      <= '0';
        pp_q      <= '0';
        arb_q     <= '0';
        bit_q     <= (others => '0');
        sampled_q <= '1';                   -- first sample only after an SCL fall
        rx_end_o  <= wr_open_q;
        rx_err_o  <= wr_open_q and wr_err_q;
        tx_end_o  <= rd_open_q;
        wr_open_q <= '0';
        rd_open_q <= '0';
        if ibi_rd_q = '1' then              -- the controller cut the payload short
          ibi_done_o <= '1';
          req_ack_o  <= '1';
          ibi_rd_q   <= '0';
        end if;
        if stop = '1' then
          state_q <= ST_IDLE;
          free_q  <= '1';
          daa_q   <= '0';
          ccc_q   <= '0';
        else
          state_q <= ST_ADDR;
          free_q  <= '0';
          if free_q = '1' then
            c_start_q <= '1';
            daa_q     <= '0';
            ccc_q     <= '0';
            if ibi_ok = '1' then
              arb_q    <= '1';
              arb_hj_q <= '0';
              arb_sh_q <= da & '1';
            elsif hj_ok = '1' then
              arb_q    <= '1';
              arb_hj_q <= '1';
              arb_sh_q <= C_ADDR_HJ & '0';
            end if;
            if state_q = ST_IDLE then
              oe_q <= oe_q;                 -- our own START: hold SDA until SCL falls
            end if;
          end if;
        end if;
      end if;

      if enable_i = '0' or chip_rst = '1' then
        state_q   <= ST_IDLE;
        oe_q      <= '0';
        free_q    <= '0';
        arb_q     <= '0';
        daa_q     <= '0';
        ccc_q     <= '0';
        wr_open_q <= '0';
        rd_open_q <= '0';
        ibi_rd_q  <= '0';
        filt_en_q <= '1';
      end if;
    end if;
  end process p_fsm;

  sda_o      <= do_q;
  sda_oe     <= oe_q;
  da_o       <= da;
  da_vld_o   <= da_vld;
  mwl_o      <= mwl;
  mrl_o      <= mrl;
  en_ibi_o   <= en_ibi;
  en_hj_o    <= en_hj;
  te_err_o   <= te_q;
  rst_chip_o <= chip_rst;
  busy_o     <= to_sl(state_q /= ST_IDLE);

end architecture rtl;
