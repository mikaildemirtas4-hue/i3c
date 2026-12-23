--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : i3c_ctrl_bit.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-93 / VHDL-2008, synthesizable
-- Requirements : I3C-CT-REQ-002, 005, 200, 201, 204, 222, 223, 309, 402
-- Description  : Bit engine of the controller. Generates START, STOP, single
--                bits and the HDR Exit and Target Reset patterns with
--                programmable timing in push-pull, open-drain and I2C mode.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.i3c_pkg.all;

entity i3c_ctrl_bit is
  generic (
    G_SYNC_STAGES : integer range 2 to 4 := 2
  );
  port (
    clk_i       : in  std_logic;
    rst_n_i     : in  std_logic;
    enable_i    : in  std_logic;
    -- Timing in clk_i cycles, each at least 4
    t_od_low_i  : in  std_logic_vector(11 downto 0);
    t_od_high_i : in  std_logic_vector(11 downto 0);
    t_pp_low_i  : in  std_logic_vector(11 downto 0);
    t_pp_high_i : in  std_logic_vector(11 downto 0);
    t_i2_low_i  : in  std_logic_vector(11 downto 0);
    t_i2_high_i : in  std_logic_vector(11 downto 0);
    t_cond_i    : in  std_logic_vector(11 downto 0);  -- START/STOP setup and hold
    t_buf_i     : in  std_logic_vector(11 downto 0);  -- bus free time after STOP
    -- Bit operation handshake
    op_i        : in  std_logic_vector(3 downto 0);
    op_valid_i  : in  std_logic;
    op_ready_o  : out std_logic;                      -- operation accepted this clock
    tx_i        : in  std_logic;
    speed_i     : in  std_logic_vector(1 downto 0);   -- 0 push-pull, 1 open drain, 2 I2C
    done_o      : out std_logic;                      -- pulse with rx_o valid
    rx_o        : out std_logic;
    free_o      : out std_logic;                      -- no transaction on the bus
    -- Pads
    sda_sync_i  : in  std_logic;                      -- synchronized SDA
    scl_o       : out std_logic;
    scl_oe      : out std_logic;
    sda_o       : out std_logic;
    sda_oe      : out std_logic;
    fsm_err_o   : out std_logic
  );
end entity i3c_ctrl_bit;

architecture rtl of i3c_ctrl_bit is

  -- Operation codes (shared with i3c_controller_core)
  constant B_START  : std_logic_vector(3 downto 0) := x"0"; -- START from a free bus
  constant B_RSTART : std_logic_vector(3 downto 0) := x"1"; -- repeated START
  constant B_STOP   : std_logic_vector(3 downto 0) := x"2";
  constant B_TX     : std_logic_vector(3 downto 0) := x"3"; -- send tx_i
  constant B_RX     : std_logic_vector(3 downto 0) := x"4"; -- release SDA, sample
  constant B_HAND   : std_logic_vector(3 downto 0) := x"5"; -- sample, take SDA over if low
  constant B_HANDAB : std_logic_vector(3 downto 0) := x"6"; -- as B_HAND, abort if high
  constant B_EXIT   : std_logic_vector(3 downto 0) := x"7"; -- HDR Exit Pattern, no STOP
  constant B_TRST   : std_logic_vector(3 downto 0) := x"8"; -- Target Reset Pattern with STOP

  subtype state_t is std_logic_vector(3 downto 0);          -- odd parity codes
  constant S_FREE  : state_t := "0001";
  constant S_START : state_t := "0010";
  constant S_LOW   : state_t := "0100";
  constant S_HIGH  : state_t := "0111";
  constant S_COND  : state_t := "1000";  -- SDA moved while SCL is high
  constant S_BUF   : state_t := "1011";
  constant S_PAT   : state_t := "1101";

  attribute fsm_encoding : string;
  attribute syn_preserve : boolean;

  signal state_q  : state_t;
  attribute fsm_encoding of state_q : signal is "none";
  attribute syn_preserve of state_q : signal is true;
  signal op_q     : std_logic_vector(3 downto 0);
  signal act_q    : std_logic;                    -- an operation owns the low phase
  signal tim_q    : unsigned(11 downto 0);
  signal high_q   : unsigned(11 downto 0);
  signal stage_q  : unsigned(3 downto 0);
  signal scl_q, sda_do_q, sda_oe_q : std_logic;
  signal rx_q     : std_logic;
  signal scl_en_q : std_logic;
  signal ready    : std_logic;
  signal low_sel, high_sel, cond_sel, buf_sel : std_logic_vector(11 downto 0);
  signal cond_q, buf_q : unsigned(11 downto 0);

begin

  low_sel  <= t_pp_low_i when speed_i = "00" else
              t_od_low_i when speed_i = "01" else
              t_i2_low_i;
  high_sel <= t_pp_high_i when speed_i = "00" else
              t_od_high_i when speed_i = "01" else
              t_i2_high_i;
  -- I2C START/STOP setup, hold and bus free times equal its high and low times
  cond_sel <= t_i2_high_i when speed_i(1) = '1' else t_cond_i;
  buf_sel  <= t_i2_low_i when speed_i(1) = '1' else t_buf_i;

  ready <= enable_i and op_valid_i and
           (to_sl(state_q = S_FREE and op_i = B_START) or
            to_sl(state_q = S_LOW and op_i /= B_START and act_q = '0'));

  p_bit : process (clk_i, rst_n_i)
  begin
    if rst_n_i = '0' then
      state_q   <= S_FREE;
      op_q      <= B_START;
      act_q     <= '0';
      tim_q     <= (others => '0');
      high_q    <= (others => '0');
      stage_q   <= (others => '0');
      cond_q    <= (others => '0');
      buf_q     <= (others => '0');
      scl_q     <= '1';
      scl_en_q  <= '0';
      sda_do_q  <= '1';
      sda_oe_q  <= '0';
      rx_q      <= '1';
      done_o    <= '0';
      fsm_err_o <= '0';
    elsif rising_edge(clk_i) then
      done_o    <= '0';
      fsm_err_o <= '0';
      scl_en_q  <= enable_i;
      if tim_q /= 0 then
        tim_q <= tim_q - 1;
      end if;

      case state_q is
        when S_FREE =>
          scl_q    <= '1';
          sda_oe_q <= '0';
          act_q    <= '0';
          if ready = '1' then
            state_q  <= S_START;
            sda_oe_q <= '1';
            sda_do_q <= '0';
            tim_q    <= unsigned(cond_sel) - 1;
          end if;

        when S_START =>                      -- SDA low, SCL still high
          if tim_q = 0 then
            scl_q   <= '0';
            state_q <= S_LOW;
            act_q   <= '0';
            tim_q   <= (others => '1');
            done_o  <= '1';
          end if;

        when S_LOW =>
          if act_q = '0' then
            -- SCL stays low until the next operation arrives. The low time is
            -- counted from here, two clocks after the real edge at the earliest.
            if ready = '1' then
              act_q  <= '1';
              op_q   <= op_i;
              high_q <= unsigned(high_sel) - 1;
              if unsigned(low_sel) > 3 then
                tim_q <= unsigned(low_sel) - 3;
              else
                tim_q <= to_unsigned(1, 12);
              end if;
              stage_q <= (others => '0');
              cond_q  <= unsigned(cond_sel);
              buf_q   <= unsigned(buf_sel);
              case op_i is
                when B_TX =>
                  sda_do_q <= tx_i;
                  sda_oe_q <= not tx_i or not (speed_i(0) or speed_i(1));
                when B_STOP =>
                  sda_do_q <= '0';
                  sda_oe_q <= '1';
                when B_HAND | B_HANDAB =>
                  sda_oe_q <= '0';
                  -- The answer has to be known before SCL rises, so the low phase
                  -- is extended by the input synchronizer delay.
                  tim_q <= unsigned(low_sel) + G_SYNC_STAGES;
                when B_EXIT | B_TRST =>
                  sda_do_q <= '1';
                  sda_oe_q <= '1';
                  state_q  <= S_PAT;
                  tim_q    <= unsigned(cond_sel);
                when others =>               -- B_RX, B_RSTART
                  sda_oe_q <= '0';
              end case;
            end if;
          elsif tim_q = 0 then
            scl_q   <= '1';
            state_q <= S_HIGH;
            tim_q   <= high_q;
            rx_q    <= sda_sync_i;
            if op_q = B_RSTART or op_q = B_STOP or (op_q = B_HANDAB and sda_sync_i = '1') then
              tim_q <= cond_q - 1;
            end if;
            if (op_q = B_HAND or op_q = B_HANDAB) and sda_sync_i = '0' then
              sda_oe_q <= '1';               -- overlap: hold the low level from here
              sda_do_q <= '0';
            end if;
          end if;

        when S_HIGH =>
          if tim_q = 0 then
            if op_q = B_RSTART or (op_q = B_HANDAB and rx_q = '1') then
              sda_oe_q <= '1';
              sda_do_q <= '0';
              tim_q    <= cond_q - 1;
              state_q  <= S_COND;
            elsif op_q = B_STOP then
              sda_oe_q <= '0';
              tim_q    <= buf_q;
              state_q  <= S_BUF;
            else
              if op_q = B_RX or op_q = B_TX then
                rx_q <= sda_sync_i;
              end if;
              scl_q   <= '0';
              act_q   <= '0';
              state_q <= S_LOW;
              done_o  <= '1';
            end if;
          end if;

        when S_COND =>                       -- repeated START hold time
          if tim_q = 0 then
            scl_q   <= '0';
            act_q   <= '0';
            state_q <= S_LOW;
            done_o  <= '1';
          end if;

        when S_BUF =>
          if tim_q = 0 then
            state_q <= S_FREE;
            act_q   <= '0';
            done_o  <= '1';
          end if;

        when S_PAT =>                        -- SDA toggles with SCL low
          if tim_q = 0 then
            tim_q   <= cond_q;
            stage_q <= stage_q + 1;
            if op_q = B_EXIT then
              if stage_q = 7 then            -- four falling edges sent, SDA is low
                act_q   <= '0';
                state_q <= S_LOW;
                done_o  <= '1';
              else
                sda_do_q <= not sda_do_q;
              end if;
            elsif stage_q <= 13 then         -- 14 edges, SDA ends high
              sda_do_q <= not sda_do_q;
            else
              -- SDA is high: SCL high, repeated START, STOP
              scl_q   <= '1';
              state_q <= S_HIGH;
              op_q    <= B_TRST;
            end if;
          end if;

        when others =>
          state_q   <= S_BUF;
          scl_q     <= '1';
          sda_oe_q  <= '0';
          tim_q     <= buf_q;
          fsm_err_o <= '1';
      end case;

      -- Tail of the Target Reset Pattern: repeated START and STOP with SCL high
      if state_q = S_HIGH and op_q = B_TRST and tim_q = 0 then
        scl_q  <= '1';
        done_o <= '0';
        act_q  <= '1';
        tim_q  <= cond_q;
        if sda_do_q = '1' then
          state_q  <= S_HIGH;
          sda_do_q <= '0';
          sda_oe_q <= '1';
        else
          sda_oe_q <= '0';
          sda_do_q <= '1';
          tim_q    <= buf_q;
          state_q  <= S_BUF;
        end if;
      end if;

      if enable_i = '0' then
        state_q  <= S_FREE;
        scl_q    <= '1';
        sda_oe_q <= '0';
        act_q    <= '0';
        done_o   <= '0';
      end if;
    end if;
  end process p_bit;

  op_ready_o <= ready;
  rx_o       <= rx_q;
  free_o     <= to_sl(state_q = S_FREE);
  scl_o      <= scl_q;
  scl_oe     <= scl_en_q;
  sda_o      <= sda_do_q;
  sda_oe     <= sda_oe_q;

end architecture rtl;
