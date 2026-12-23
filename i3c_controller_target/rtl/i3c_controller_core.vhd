--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_controller_core.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-002, 004, 005, 201-227, 309, 401, 405
-- Description  : Controller protocol engine. Executes transfer, CCC, ENTDAA
--                and pattern commands, and serves In-Band Interrupts and
--                Hot-Join requests, also when they win the arbitration of a
--                command.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_controller_core is
  generic (
    G_CLK_KHZ     : positive := 200000;
    G_SYNC_STAGES : integer range 2 to 4 := 2
  );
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
end entity i3c_controller_core;

architecture rtl of i3c_controller_core is

  constant B_START  : std_logic_vector(3 downto 0) := x"0";
  constant B_RSTART : std_logic_vector(3 downto 0) := x"1";
  constant B_STOP   : std_logic_vector(3 downto 0) := x"2";
  constant B_TX     : std_logic_vector(3 downto 0) := x"3";
  constant B_RX     : std_logic_vector(3 downto 0) := x"4";
  constant B_HAND   : std_logic_vector(3 downto 0) := x"5";
  constant B_HANDAB : std_logic_vector(3 downto 0) := x"6";
  constant B_EXIT   : std_logic_vector(3 downto 0) := x"7";
  constant B_TRST   : std_logic_vector(3 downto 0) := x"8";

  constant SP_PP : std_logic_vector(1 downto 0) := "00";
  constant SP_OD : std_logic_vector(1 downto 0) := "01";
  constant SP_I2 : std_logic_vector(1 downto 0) := "10";

  subtype state_t is std_logic_vector(5 downto 0);
  -- Odd parity state codes, see i3c_target_core
  constant C_IDLE      : state_t := "000001";
  constant C_HOLD      : state_t := "000010";
  constant C_BEGIN     : state_t := "000100";
  constant C_START     : state_t := "000111";
  constant C_HEAD      : state_t := "001000";
  constant C_HEAD_ACK  : state_t := "001011";
  constant C_CODE      : state_t := "001101";
  constant C_WLOAD     : state_t := "001110";
  constant C_WDATA     : state_t := "010000";
  constant C_RDATA     : state_t := "010011";
  constant C_RT        : state_t := "010101";
  constant C_RPUSH     : state_t := "010110";
  constant C_RABORT    : state_t := "011001";
  constant C_DAA_ID    : state_t := "011010";
  constant C_DAA_ADR   : state_t := "011100";
  constant C_DAA_ACK   : state_t := "011111";
  constant C_DAA_NEXT  : state_t := "100000";
  constant C_DAA_CHK   : state_t := "100011";
  constant C_IBI_DEC   : state_t := "100101";
  constant C_IBI_ACK   : state_t := "100110";
  constant C_IBI_PUSH  : state_t := "101001";
  constant C_IBI_DATA  : state_t := "101010";
  constant C_IBI_T     : state_t := "101100";
  constant C_IBI_END   : state_t := "101111";
  constant C_PAT_START : state_t := "110001";
  constant C_PAT       : state_t := "110010";
  constant C_STOP      : state_t := "110100";
  constant C_RSP       : state_t := "110111";
  constant C_DECODE    : state_t := "111000";
  -- Header being sent
  constant H_7EW    : std_logic_vector(1 downto 0) := "00";
  constant H_7ER    : std_logic_vector(1 downto 0) := "01";
  constant H_ADDR   : std_logic_vector(1 downto 0) := "10";
  constant H_LISTEN : std_logic_vector(1 downto 0) := "11";

  constant C_STALL : positive := cyc(G_CLK_KHZ, 90000);

  signal state_q     : state_t;
  attribute fsm_encoding : string;
  attribute syn_preserve : boolean;
  attribute fsm_encoding of state_q : signal is "none";
  attribute syn_preserve of state_q : signal is true;

  signal op_q        : std_logic_vector(3 downto 0);
  signal op_valid_q  : std_logic;
  signal op_ready    : std_logic;
  signal op_tx_q     : std_logic;
  signal op_spd_q    : std_logic_vector(1 downto 0);
  signal done, rxb, bus_free, bit_err : std_logic;

  signal c_op_q      : std_logic_vector(1 downto 0);
  signal c_addr_q    : std_logic_vector(6 downto 0);
  signal c_rnw_q, c_i2c_q, c_hdr7e_q, c_stop_q, c_ccc_en_q, c_db_en_q : std_logic;
  signal c_ccc_q, c_db_q : std_logic_vector(7 downto 0);
  signal c_len_q     : unsigned(15 downto 0);

  signal hsel_q      : std_logic_vector(1 downto 0);
  signal sh_q        : std_logic_vector(8 downto 0);
  signal rx_sh_q     : std_logic_vector(7 downto 0);
  signal bit_q       : unsigned(5 downto 0);
  signal arb_q       : std_logic;    -- header can be arbitrated (after START)
  signal lost_q      : std_logic;
  signal pend_q      : std_logic;    -- a command waits behind an IBI
  signal sr_done_q   : std_logic;    -- the read abort already made the repeated START
  signal db_sent_q   : std_logic;
  signal cnt_q       : unsigned(15 downto 0);
  signal last_q      : std_logic;    -- the byte in progress is the last one of c_len_q
  signal short_q     : std_logic;    -- a read ended before c_len_q bytes
  signal status_q    : std_logic_vector(3 downto 0);
  signal more_q      : std_logic;
  signal ibi_acc_q   : std_logic;
  signal ibi_pl_q    : std_logic;
  signal ibi_cnt_q   : unsigned(7 downto 0);
  signal ibi_data_q  : std_logic_vector(9 downto 0);
  signal id_q        : std_logic_vector(63 downto 0);
  signal retry_q     : std_logic;
  signal fast_q      : std_logic;    -- spike filters of the targets are known to be off
  signal rsp_en_q    : std_logic;    -- the STOP in progress ends a command
  signal stall_q     : integer range 0 to C_STALL;
  signal low_q       : unsigned(11 downto 0);
  signal cmd_ready_q, tx_ready_q : std_logic;
  signal sda_meta_q  : std_logic_vector(G_SYNC_STAGES-1 downto 0);
  signal sda_s       : std_logic;
  signal fsm_err_q   : std_logic;
  attribute async_reg : string;
  attribute async_reg of sda_meta_q : signal is "true";

begin

  p_sync : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      sda_meta_q <= (others => '1');
    elsif rising_edge(clk_i) then
      sda_meta_q <= sda_meta_q(G_SYNC_STAGES-2 downto 0) & to_x01(sda_i);
    end if;
  end process p_sync;
  sda_s <= sda_meta_q(G_SYNC_STAGES-1);

  u_bit : entity work.i3c_ctrl_bit
    generic map (
      G_SYNC_STAGES => G_SYNC_STAGES
    )
    port map (
      clk_i       => clk_i,
      rst_n_i     => rst_n_i,
      enable_i    => enable_i,
      t_od_low_i  => t_od_low_i,
      t_od_high_i => t_od_high_i,
      t_pp_low_i  => t_pp_low_i,
      t_pp_high_i => t_pp_high_i,
      t_i2_low_i  => t_i2_low_i,
      t_i2_high_i => t_i2_high_i,
      t_cond_i    => t_cond_i,
      t_buf_i     => t_buf_i,
      op_i        => op_q,
      op_valid_i  => op_valid_q,
      op_ready_o  => op_ready,
      tx_i        => op_tx_q,
      speed_i     => op_spd_q,
      done_o      => done,
      rx_o        => rxb,
      free_o      => bus_free,
      sda_sync_i  => sda_s,
      scl_o       => scl_o,
      scl_oe      => scl_oe,
      sda_o       => sda_o,
      sda_oe      => sda_oe,
      fsm_err_o   => bit_err
    );

  p_fsm : process (clk_i, rst_n_i)
    -- Bit operation to start in this clock
    variable v_go   : std_logic;
    variable v_op   : std_logic_vector(3 downto 0);
    variable v_tx   : std_logic;
    variable v_spd  : std_logic_vector(1 downto 0);
    -- Common transitions, resolved after the case statement
    variable v_head : std_logic;                     -- begin the header hsel_q
    variable v_end  : std_logic;                     -- command finished
    variable v_stat : std_logic_vector(3 downto 0);
    variable v_byte : std_logic_vector(7 downto 0);
    variable v_dspd : std_logic_vector(1 downto 0);  -- data phase speed
    variable v_wait : std_logic;                     -- stall timer runs
    variable v_load : std_logic;                     -- accept a command
    variable v_bad  : std_logic;
  begin
    if rst_n_i = '0' then
      state_q     <= C_IDLE;
      op_q        <= B_START;
      op_valid_q  <= '0';
      op_tx_q     <= '1';
      op_spd_q    <= SP_OD;
      c_op_q      <= C_OP_XFER;
      c_addr_q    <= (others => '0');
      c_rnw_q     <= '0';
      c_i2c_q     <= '0';
      c_hdr7e_q   <= '0';
      c_stop_q    <= '1';
      c_ccc_en_q  <= '0';
      c_db_en_q   <= '0';
      c_ccc_q     <= (others => '0');
      c_db_q      <= (others => '0');
      c_len_q     <= (others => '0');
      hsel_q      <= H_7EW;
      sh_q        <= (others => '1');
      rx_sh_q     <= (others => '0');
      bit_q       <= (others => '0');
      arb_q       <= '0';
      lost_q      <= '0';
      pend_q      <= '0';
      sr_done_q   <= '0';
      db_sent_q   <= '0';
      cnt_q       <= (others => '0');
      last_q      <= '0';
      short_q     <= '0';
      status_q    <= C_RSP_OK;
      more_q      <= '0';
      ibi_acc_q   <= '0';
      ibi_pl_q    <= '0';
      ibi_cnt_q   <= (others => '0');
      ibi_data_q  <= (others => '0');
      id_q        <= (others => '0');
      retry_q     <= '0';
      fast_q      <= '0';
      rsp_en_q    <= '0';
      stall_q     <= 0;
      low_q       <= (others => '0');
      cmd_ready_q <= '0';
      tx_ready_q  <= '0';
      daa_valid_o <= '0';
      ibi_ovf_o   <= '0';
      hold_err_o  <= '0';
      fsm_err_q   <= '0';
    elsif rising_edge(clk_i) then
      cmd_ready_q <= '0';
      tx_ready_q  <= '0';
      daa_valid_o <= '0';
      ibi_ovf_o   <= '0';
      hold_err_o  <= '0';
      fsm_err_q   <= '0';
      v_go   := '0';
      v_op   := B_TX;
      v_tx   := '1';
      v_spd  := SP_PP;
      v_head := '0';
      v_end  := '0';
      v_stat := C_RSP_OK;
      v_wait := '0';
      v_load := '0';
      v_byte := rx_sh_q(6 downto 0) & rxb;
      v_dspd := c_i2c_q & '0';
      if op_ready = '1' then
        op_valid_q <= '0';
      end if;

      last_q <= to_sl(cnt_q + 1 = c_len_q);  -- cnt_q changes once per byte

      -- A target holds SDA low on a free bus: it asks for a START
      if bus_free = '0' or sda_s = '1' then
        low_q <= (others => '0');
      elsif low_q /= unsigned(t_cond_i) then
        low_q <= low_q + 1;
      end if;

      case state_q is

        when C_IDLE =>
          pend_q    <= '0';
          sr_done_q <= '0';
          if cmd_valid_i = '1' and cmd_ready_q = '0' then
            v_load := '1';
          elsif ibi_en_i = '1' and bus_free = '1' and low_q = unsigned(t_cond_i) then
            hsel_q  <= H_LISTEN;
            v_go    := '1';
            v_op    := B_START;
            state_q <= C_START;
          end if;

        when C_HOLD =>                       -- SCL low, bus kept for the next command
          v_wait := '1';
          if cmd_valid_i = '1' and cmd_ready_q = '0' then
            v_load := '1';
          elsif stall_q = C_STALL then
            hold_err_o <= '1';
            v_go     := '1';
            v_op     := B_STOP;
            v_spd    := SP_OD;
            rsp_en_q <= '0';
            state_q  <= C_STOP;
          end if;

        when C_DECODE =>                     -- check the command and choose its first step
          state_q <= C_BEGIN;
          hsel_q  <= H_ADDR;
          v_bad   := '0';
          case c_op_q is
            when C_OP_XFER =>
              if c_hdr7e_q = '1' or c_ccc_en_q = '1' then
                hsel_q <= H_7EW;
              end if;
              v_bad := (c_rnw_q and to_sl(c_len_q = 0))
                       or (c_ccc_en_q and c_i2c_q)
                       or (c_ccc_en_q and not c_ccc_q(7) and c_rnw_q)
                       or (c_ccc_en_q and to_sl(c_ccc_q = C_CCC_ENTDAA_B));
            when C_OP_DAA =>
              c_ccc_q  <= C_CCC_ENTDAA_B;
              c_stop_q <= '1';
              hsel_q   <= H_7EW;
              v_bad    := not daa_addr_valid_i;
            when others =>                   -- HDR Exit Pattern, Target Reset Pattern
              v_go := '1';
              if bus_free = '1' then
                v_op    := B_START;
                state_q <= C_PAT_START;
              else
                state_q   <= C_PAT;
                sr_done_q <= '0';
                v_op      := B_EXIT;
                if c_op_q = C_OP_TGT_RST then
                  v_op := B_TRST;
                end if;
              end if;
          end case;
          if v_bad = '1' then
            status_q <= C_RSP_BAD_CMD;
            state_q  <= C_RSP;
          end if;

        when C_BEGIN =>                      -- make the START or repeated START
          lost_q <= '0';
          if sr_done_q = '1' then
            sr_done_q <= '0';
            arb_q     <= '0';
            v_head    := '1';
          else
            v_go    := '1';
            state_q <= C_START;
            v_op    := B_RSTART;
            v_spd   := SP_OD;
            if bus_free = '1' then
              v_op := B_START;
            end if;
            if c_i2c_q = '1' or (hsel_q = H_7EW and fast_q = '0') then
              v_spd := SP_I2;
            end if;
          end if;

        when C_START =>
          if done = '1' then
            arb_q  <= to_sl(op_q = B_START);
            lost_q <= '0';
            v_head := '1';
          end if;

        ---------------------------------------------------------------- header, 8 bits
        when C_HEAD =>
          if done = '1' then
            rx_sh_q <= v_byte;
            sh_q    <= sh_q(7 downto 0) & '1';
            bit_q   <= bit_q + 1;
            v_go    := '1';
            v_spd   := op_spd_q;
            v_tx    := sh_q(7);
            if lost_q = '1' or (arb_q = '1' and op_tx_q = '1' and rxb = '0') then
              lost_q <= '1';
              v_tx   := '1';                 -- lost arbitration: listen only
            end if;
            if bit_q = 7 then
              bit_q <= (others => '0');
              if lost_q = '1' or (arb_q = '1' and op_tx_q = '1' and rxb = '0') then
                v_go    := '0';
                state_q <= C_IBI_DEC;
              else
                state_q <= C_HEAD_ACK;
                if op_spd_q = SP_PP then
                  v_spd := SP_OD;            -- acknowledge is always open drain
                end if;
                v_op := B_RX;
                if hsel_q = H_7EW or (hsel_q = H_ADDR and c_rnw_q = '0' and c_i2c_q = '0') then
                  v_op := B_HAND;
                end if;
              end if;
            end if;
          end if;

        when C_HEAD_ACK =>
          if done = '1' then
            if rxb = '1' then
              v_end := '1';
              case hsel_q is
                when H_7EW  =>
                  v_stat := C_RSP_NO_BCAST;
                when H_ADDR =>
                  v_stat := C_RSP_NACK_ADDR;
                -- nobody left without address
                when H_7ER  =>
                  v_stat := C_RSP_OK;
                when others =>
                  v_end   := '0';                       -- false request: free the bus
                  state_q <= C_IBI_END;
              end case;
            else
              case hsel_q is
                when H_7EW =>
                  fast_q <= '1';
                  if c_op_q = C_OP_DAA or c_ccc_en_q = '1' then
                    state_q <= C_CODE;
                    sh_q    <= c_ccc_q(6 downto 0) & odd_par(c_ccc_q) & '1';
                    v_go    := '1';
                    v_tx    := c_ccc_q(7);
                  else
                    hsel_q  <= H_ADDR;
                    state_q <= C_BEGIN;
                  end if;
                when H_7ER =>
                  state_q <= C_DAA_ID;
                  v_go    := '1';
                  v_op    := B_RX;
                  v_spd   := SP_OD;
                when others =>
                  if c_rnw_q = '1' then
                    state_q <= C_RDATA;
                    v_go    := '1';
                    v_op    := B_RX;
                    v_spd   := v_dspd;
                  elsif c_len_q = 0 then
                    v_end := '1';
                  else
                    state_q <= C_WLOAD;
                  end if;
              end case;
            end if;
          end if;

        ---------------------------------------------------------------- CCC code, defining byte
        when C_CODE =>
          if done = '1' then
            bit_q <= bit_q + 1;
            sh_q  <= sh_q(7 downto 0) & '1';
            v_go  := '1';
            v_tx  := sh_q(8);
            if bit_q = 8 then
              bit_q <= (others => '0');
              v_go  := '0';
              if c_op_q = C_OP_DAA then
                hsel_q  <= H_7ER;
                state_q <= C_BEGIN;
              elsif c_db_en_q = '1' and db_sent_q = '0' then
                db_sent_q <= '1';
                v_go      := '1';
                v_tx      := c_db_q(7);
                sh_q      <= c_db_q(6 downto 0) & odd_par(c_db_q) & '1';
              elsif c_ccc_q(7) = '1' then
                hsel_q  <= H_ADDR;
                state_q <= C_BEGIN;
              elsif c_len_q = 0 then
                v_end := '1';
              else
                state_q <= C_WLOAD;
              end if;
            end if;
          end if;

        ---------------------------------------------------------------- write data
        when C_WLOAD =>
          v_wait := '1';
          if tx_valid_i = '1' and tx_ready_q = '0' then
            tx_ready_q <= '1';
            sh_q       <= tx_data_i(6 downto 0) & odd_par(tx_data_i) & '1';
            v_go       := '1';
            v_tx       := tx_data_i(7);
            v_spd      := v_dspd;
            state_q    <= C_WDATA;
          elsif stall_q = C_STALL then
            v_end  := '1';
            v_stat := C_RSP_STALL;
          end if;

        when C_WDATA =>
          if done = '1' then
            bit_q <= bit_q + 1;
            sh_q  <= sh_q(7 downto 0) & '1';
            v_go  := '1';
            v_tx  := sh_q(8);
            v_spd := v_dspd;
            if bit_q = 7 and c_i2c_q = '1' then
              v_op := B_RX;
            elsif bit_q = 8 then
              bit_q <= (others => '0');
              v_go  := '0';
              if c_i2c_q = '1' and rxb = '1' then
                v_end  := '1';
                v_stat := C_RSP_NACK_DATA;
              else
                cnt_q <= cnt_q + 1;
                if last_q = '1' then
                  v_end := '1';
                else
                  state_q <= C_WLOAD;
                end if;
              end if;
            end if;
          end if;

        ---------------------------------------------------------------- read data
        when C_RDATA =>
          if done = '1' then
            rx_sh_q <= v_byte;
            bit_q   <= bit_q + 1;
            v_go    := '1';
            v_op    := B_RX;
            v_spd   := v_dspd;
            if bit_q = 7 then
              bit_q   <= (others => '0');
              state_q <= C_RT;
              if c_i2c_q = '1' then
                v_op := B_TX;
                v_tx := last_q;
              elsif last_q = '1' then
                v_op := B_HANDAB;
              else
                v_op := B_HAND;
              end if;
            end if;
          end if;

        when C_RT =>
          if done = '1' then
            cnt_q     <= cnt_q + 1;
            short_q   <= not last_q;
            more_q    <= (rxb or c_i2c_q) and not last_q;
            sr_done_q <= to_sl(op_q = B_HANDAB) and rxb;
            state_q   <= C_RPUSH;
          end if;

        when C_RPUSH =>
          v_wait := '1';
          if rx_ready_i = '1' then
            if more_q = '1' then
              state_q <= C_RDATA;
              v_go    := '1';
              v_op    := B_RX;
              v_spd   := v_dspd;
            else
              v_end := '1';
              if short_q = '1' then
                v_stat := C_RSP_SHORT;
              end if;
            end if;
          elsif stall_q = C_STALL then
            state_q <= C_RABORT;             -- finish the pending byte, then stop
            v_stat  := C_RSP_STALL;
            if more_q = '1' then
              v_go  := '1';
              v_op  := B_RX;
              v_spd := v_dspd;
            else
              v_end := '1';
            end if;
          end if;

        when C_RABORT =>                     -- read one more byte and refuse the rest
          if done = '1' then
            bit_q <= bit_q + 1;
            v_go  := '1';
            v_op  := B_RX;
            v_spd := v_dspd;
            if bit_q = 7 then
              v_op := B_HANDAB;
              if c_i2c_q = '1' then
                v_op := B_TX;
              end if;
            elsif bit_q = 8 then
              v_go   := '0';
              v_end  := '1';
              v_stat := C_RSP_STALL;
            end if;
          end if;

        ---------------------------------------------------------------- ENTDAA
        when C_DAA_ID =>
          if done = '1' then
            id_q  <= id_q(62 downto 0) & rxb;
            bit_q <= bit_q + 1;
            v_go  := '1';
            v_op  := B_RX;
            v_spd := SP_OD;
            if bit_q = 63 then
              state_q <= C_DAA_ADR;
              v_op    := B_TX;
              v_tx    := daa_addr_i(6);
              sh_q    <= daa_addr_i(5 downto 0) & odd_par(daa_addr_i) & "11";
            end if;
          end if;

        when C_DAA_ADR =>
          if done = '1' then
            bit_q <= bit_q + 1;
            sh_q  <= sh_q(7 downto 0) & '1';
            v_go  := '1';
            v_tx  := sh_q(8);
            v_spd := SP_OD;
            if bit_q = 7 then
              bit_q   <= (others => '0');
              v_op    := B_RX;
              state_q <= C_DAA_ACK;
            end if;
          end if;

        when C_DAA_ACK =>
          if done = '1' then
            hsel_q  <= H_7ER;
            state_q <= C_BEGIN;
            if rxb = '0' then
              daa_valid_o <= '1';
              retry_q     <= '0';
              cnt_q       <= cnt_q + 1;
              state_q     <= C_DAA_NEXT;
            elsif retry_q = '1' then
              v_end  := '1';
              v_stat := C_RSP_DAA_FAIL;
            else
              retry_q <= '1';
            end if;
          end if;

        when C_DAA_NEXT =>                   -- two clocks for the host to update daa_addr_i
          bit_q <= bit_q + 1;
          if bit_q /= 0 then
            bit_q   <= (others => '0');
            state_q <= C_DAA_CHK;
          end if;

        when C_DAA_CHK =>
          if daa_addr_valid_i = '1' then
            state_q <= C_BEGIN;
          else
            v_end  := '1';
            v_stat := C_RSP_DAA_FAIL;
          end if;

        ---------------------------------------------------------------- IBI and Hot-Join
        when C_IBI_DEC =>                    -- one clock to look up, one to answer
          ibi_cnt_q <= (others => '0');
          if bit_q = 0 then
            bit_q <= bit_q + 1;
            if rx_sh_q = C_ADDR_HJ & '0' then
              ibi_acc_q <= hj_accept_i and ibi_ready_i;
              ibi_pl_q  <= '0';
              fast_q    <= '0';              -- the newcomer still filters: slow header
            else
              ibi_acc_q <= ibi_accept_i and rx_sh_q(0) and ibi_ready_i;
              ibi_pl_q  <= ibi_payload_i;
            end if;
          else
            bit_q   <= (others => '0');
            state_q <= C_IBI_ACK;
            v_go    := '1';
            v_tx    := not ibi_acc_q;
            v_spd   := SP_OD;
          end if;

        when C_IBI_ACK =>
          if done = '1' then
            ibi_data_q <= (not ibi_pl_q) & '1' & rx_sh_q;
            if ibi_acc_q = '1' then
              state_q <= C_IBI_PUSH;
            else
              state_q <= C_IBI_END;
            end if;
          end if;

        when C_IBI_PUSH =>
          v_wait := '1';
          if ibi_ready_i = '1' or stall_q = C_STALL then
            ibi_ovf_o <= not ibi_ready_i;
            if ibi_data_q(9) = '1' then
              state_q <= C_IBI_END;
            else
              state_q <= C_IBI_DATA;
              v_go    := '1';
              v_op    := B_RX;
            end if;
          end if;

        when C_IBI_DATA =>
          if done = '1' then
            rx_sh_q <= v_byte;
            bit_q   <= bit_q + 1;
            v_go    := '1';
            v_op    := B_RX;
            if bit_q = 7 then
              bit_q     <= (others => '0');
              ibi_cnt_q <= ibi_cnt_q + 1;
              state_q   <= C_IBI_T;
              v_op      := B_HAND;
              if ibi_cnt_q + 1 >= unsigned(ibi_max_i) then
                v_op := B_HANDAB;
              end if;
            end if;
          end if;

        when C_IBI_T =>
          if done = '1' then
            sr_done_q  <= to_sl(op_q = B_HANDAB) and rxb;
            ibi_data_q <= (to_sl(op_q = B_HANDAB) or not rxb) & '0' & rx_sh_q;
            state_q    <= C_IBI_PUSH;
          end if;

        when C_IBI_END =>
          if pend_q = '1' then
            state_q <= C_BEGIN;
          else
            v_go     := '1';
            v_op     := B_STOP;
            v_spd    := SP_OD;
            rsp_en_q <= '0';
            state_q  <= C_STOP;
          end if;

        ---------------------------------------------------------------- patterns
        when C_PAT_START =>
          if done = '1' then
            state_q <= C_PAT;
            v_go    := '1';
            v_op    := B_EXIT;
            if c_op_q = C_OP_TGT_RST then
              v_op := B_TRST;
            end if;
          end if;

        when C_PAT =>
          if done = '1' then
            if c_op_q = C_OP_TGT_RST then
              state_q <= C_RSP;              -- the pattern contains its STOP
              fast_q  <= '0';
            else
              c_stop_q <= '1';
              v_end    := '1';
            end if;
          end if;

        ---------------------------------------------------------------- finish
        when C_STOP =>
          if done = '1' then
            sr_done_q <= '0';
            if rsp_en_q = '1' then
              state_q <= C_RSP;
            else
              state_q <= C_IDLE;
            end if;
          end if;

        when C_RSP =>
          v_wait := not bus_free;
          if rsp_ready_i = '1' then
            pend_q <= '0';
            if bus_free = '1' then
              state_q <= C_IDLE;
            else
              state_q <= C_HOLD;
            end if;
          end if;

        when others =>
          fsm_err_q <= '1';                  -- illegal code: STOP and start over
          rsp_en_q  <= '0';
          state_q   <= C_IDLE;
      end case;

      -- Command acceptance
      if v_load = '1' then
        cmd_ready_q <= '1';
        c_op_q      <= cmd_op_i;
        c_addr_q    <= cmd_addr_i;
        c_rnw_q     <= cmd_rnw_i;
        c_i2c_q     <= cmd_i2c_i and to_sl(cmd_op_i = C_OP_XFER);
        c_hdr7e_q   <= cmd_hdr7e_i;
        c_stop_q    <= cmd_stop_i;
        c_ccc_en_q  <= cmd_ccc_en_i;
        c_ccc_q     <= cmd_ccc_i;
        c_db_en_q   <= cmd_db_en_i;
        c_db_q      <= cmd_db_i;
        c_len_q     <= unsigned(cmd_len_i);
        cnt_q       <= (others => '0');
        db_sent_q   <= '0';
        retry_q     <= '0';
        status_q    <= C_RSP_OK;
        pend_q      <= '1';
        bit_q       <= (others => '0');
        state_q     <= C_DECODE;
      end if;

      -- Send the first header bit
      if v_head = '1' then
        state_q <= C_HEAD;
        bit_q   <= (others => '0');
        v_go    := '1';
        v_op    := B_TX;
        case hsel_q is
          when H_7EW  =>
            sh_q <= '0' & C_ADDR_BCAST(5 downto 0) & '0' & '1';
          when H_7ER  =>
            sh_q <= '0' & C_ADDR_BCAST(5 downto 0) & '1' & '1';
          when H_ADDR =>
            sh_q <= '0' & c_addr_q(5 downto 0) & c_rnw_q & '1';
          when others =>
            sh_q <= (others => '1');
        end case;
        v_tx := '1';
        if hsel_q = H_ADDR then
          v_tx := c_addr_q(6);
        end if;
        if (c_i2c_q = '1' and hsel_q = H_ADDR)
          or ((hsel_q = H_7EW or hsel_q = H_LISTEN) and fast_q = '0') then
          v_spd := SP_I2;
        elsif state_q = C_START and op_q = B_START then
          v_spd := SP_OD;
        else
          v_spd := SP_PP;
        end if;
      end if;

      -- Command finished: STOP, or keep the bus
      if v_end = '1' then
        status_q <= v_stat;
        if c_stop_q = '1' or (v_stat /= C_RSP_OK and v_stat /= C_RSP_SHORT) then
          v_go     := '1';
          v_op     := B_STOP;
          v_spd    := SP_OD;
          if c_i2c_q = '1' then
            v_spd := SP_I2;
          end if;
          rsp_en_q <= '1';
          state_q  <= C_STOP;
        else
          v_go    := '0';
          state_q <= C_RSP;
        end if;
        bit_q <= (others => '0');
      end if;

      if v_go = '1' then
        op_valid_q <= '1';
        op_q       <= v_op;
        op_tx_q    <= v_tx;
        op_spd_q   <= v_spd;
      end if;

      if v_wait = '0' then
        stall_q <= 0;
      elsif stall_q /= C_STALL then
        stall_q <= stall_q + 1;
      end if;

      if enable_i = '0' then
        state_q     <= C_IDLE;
        op_valid_q  <= '0';
        pend_q      <= '0';
        cmd_ready_q <= '0';
        fast_q      <= '0';
      end if;
    end if;
  end process p_fsm;

  cmd_ready_o  <= cmd_ready_q;
  rsp_valid_o  <= to_sl(state_q = C_RSP);
  rsp_status_o <= status_q;
  rsp_len_o    <= std_logic_vector(cnt_q);
  tx_ready_o   <= tx_ready_q;
  rx_valid_o   <= to_sl(state_q = C_RPUSH);
  rx_data_o    <= rx_sh_q;
  daa_id_o     <= id_q;
  ibi_addr_o   <= rx_sh_q(7 downto 1);
  ibi_valid_o  <= to_sl(state_q = C_IBI_PUSH);
  ibi_data_o   <= ibi_data_q;
  busy_o       <= not (to_sl(state_q = C_IDLE) and bus_free);
  fsm_err_o    <= fsm_err_q or bit_err;

end architecture rtl;
