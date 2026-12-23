--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_random.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Constrained-random system test with one controller and
--                three targets on unrelated clocks. Payloads are checked end
--                to end while targets send interrupts at random times. The
--                second part injects bus noise and checks the documented
--                recovery sequence.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.i3c_pkg.all;
use work.tb_pkg.all;

entity tb_random is
  generic (
    G_SEED : positive := 1;
    G_RUNS : positive := 400
  );
end entity tb_random;

architecture sim of tb_random is
  constant N : natural := 3;
  type tv is array (0 to N-1) of time;
  -- Controller 200 MHz; targets asynchronous to it and to each other
  constant T_HALF : tv := (2437 ps, 3121 ps, 2713 ps);
  type kv is array (0 to N-1) of positive;
  constant KHZ : kv := (205170, 160205, 184298);

  shared variable sb_v : score_t;
  signal stop_sim : boolean := false;
  signal clk, rst_n : std_logic := '0';
  signal scl, sda, scl_d, sda_d : std_logic;
  signal c_scl, c_scloe, c_sda, c_sdaoe : std_logic;
  signal noise_scl, noise_sda : std_logic := 'Z';
  signal cv, cr, crnw, c7e, cstop, cccen, i2c : std_logic := '0';
  signal cop : std_logic_vector(1 downto 0) := "00";
  signal caddr, daa : std_logic_vector(6 downto 0) := "0001000";
  signal cccc : byte_t := x"00";
  signal clen, rlen : std_logic_vector(15 downto 0) := (others => '0');
  signal rv, dv, dav, txr, rxv, ibv, ctl_en : std_logic := '0';
  signal rst : std_logic_vector(3 downto 0);
  signal txd, rxd : byte_t;
  signal ibd : std_logic_vector(9 downto 0);
  signal txcnt : natural := 0;
  type sv is array (0 to N-1) of std_logic;
  type nv is array (0 to N-1) of natural;
  type bv is array (0 to N-1) of byte_t;
  signal ireq, idone, iack, ferr : sv := (others => '0');
  signal rbad, rcnt, icnt : nv := (others => 0);
  signal dagot : bv;
  signal davld : sv;
  signal ibase : natural := 0;
  signal ibi_run : boolean := false;
  signal ihdr, ibad, cbad, crx, ihave : natural := 0;
  signal rexp : natural := 0;
  signal daa_rst : std_logic := '0';
  signal rspn : natural := 0;
  signal lfsr_s : nv := (others => 0);
begin
  clk <= not clk after 2.5 ns when not stop_sim;
  scl <= c_scl when c_scloe = '1' else 'Z';
  scl <= noise_scl;
  scl <= 'H';
  sda <= c_sda when c_sdaoe = '1' else 'Z';
  sda <= noise_sda;
  sda <= 'H';
  scl_d <= transport scl after 1.3 ns;
  sda_d <= transport sda after 1.9 ns;

  u_c : entity work.i3c_controller_core
    generic map (
      G_CLK_KHZ => 200000
    )
    port map (
      clk_i            => clk,
      rst_n_i          => rst_n,
      enable_i         => ctl_en,
      t_od_low_i       => x"028",
      t_od_high_i      => x"009",
      t_pp_low_i       => x"009",
      t_pp_high_i      => x"008",
      t_i2_low_i       => x"104",
      t_i2_high_i      => x"0F0",
      t_cond_i         => x"008",
      t_buf_i          => x"010",
      cmd_valid_i      => cv,
      cmd_ready_o      => cr,
      cmd_op_i         => cop,
      cmd_addr_i       => caddr,
      cmd_rnw_i        => crnw,
      cmd_i2c_i        => i2c,
      cmd_hdr7e_i      => c7e,
      cmd_stop_i       => cstop,
      cmd_ccc_en_i     => cccen,
      cmd_ccc_i        => cccc,
      cmd_db_en_i      => '0',
      cmd_db_i         => x"00",
      cmd_len_i        => clen,
      rsp_valid_o      => rv,
      rsp_ready_i      => '1',
      rsp_status_o     => rst,
      rsp_len_o        => rlen,
      tx_data_i        => txd,
      tx_valid_i       => '1',
      tx_ready_o       => txr,
      rx_data_o        => rxd,
      rx_valid_o       => rxv,
      rx_ready_i       => '1',
      daa_addr_i       => daa,
      daa_addr_valid_i => '1',
      daa_valid_o      => dv,
      daa_id_o         => open,
      ibi_en_i         => '1',
      ibi_addr_o       => open,
      ibi_accept_i     => '1',
      ibi_payload_i    => '1',
      ibi_max_i        => x"08",
      hj_accept_i      => '1',
      ibi_valid_o      => ibv,
      ibi_ready_i      => '1',
      ibi_data_o       => ibd,
      ibi_ovf_o        => open,
      busy_o           => open,
      fsm_err_o        => open,
      hold_err_o       => open,
      scl_i            => scl_d,
      sda_i            => sda_d,
      scl_o            => c_scl,
      scl_oe           => c_scloe,
      sda_o            => c_sda,
      sda_oe           => c_sdaoe
    );

  -- Write data is a byte counter modulo 251, so losses and repeats are visible
  txd <= sl(txcnt mod 251, 8);

  g_t : for i in 0 to N-1 generate
    signal tclk, trst_n, o, oe, od, oed, v, r : std_logic := '0';
    signal rd, tx : byte_t;
    signal cnt, exp : natural := 0;
    signal req : std_logic := '0';
  begin
    tclk   <= not tclk after T_HALF(i) when not stop_sim;
    trst_n <= rst_n after 20 ns;
    od  <= transport o after 2 ns;
    oed <= transport oe after 2 ns;
    sda <= od when oed = '1' else 'Z';
    tx  <= sl((cnt * 7 + i * 31) mod 256, 8);
    u_t : entity work.i3c_target_core
      generic map (
        G_CLK_KHZ     => KHZ(i),
        G_STATIC_ADDR => sl(16#50# + i, 7),
        G_PID         => x"0123456789" & sl(16#F0# - i, 8),
        G_BCR         => x"07",
        G_DCR         => sl(i, 8),
        G_MWL         => 0,
        G_MRL         => 0,
        G_FILTER_NS   => 50
      )
      port map (
        clk_i         => tclk,
        rst_n_i       => trst_n,
        enable_i      => '1',
        scl_i         => scl_d,
        sda_i         => sda_d,
        sda_o         => o,
        sda_oe        => oe,
        rx_data_o     => rd,
        rx_valid_o    => v,
        rx_ready_i    => '1',
        rx_end_o      => open,
        rx_err_o      => open,
        tx_data_i     => tx,
        tx_last_i     => '0',
        tx_valid_i    => '1',
        tx_ready_o    => r,
        tx_end_o      => open,
        ibi_req_i     => req,
        ibi_mdb_i     => sl(16#80# + i, 8),
        ibi_len_i     => sl(i, 8),
        ibi_payload_i => x"04030201",
        ibi_done_o    => idone(i),
        hj_req_i      => '0',
        hj_done_o     => open,
        req_ack_o     => iack(i),
        pend_int_i    => "0000",
        status_msb_i  => x"00",
        da_o          => dagot(i)(6 downto 0),
        da_vld_o      => davld(i),
        mwl_o         => open,
        mrl_o         => open,
        en_ibi_o      => open,
        en_hj_o       => open,
        act_state_o   => open,
        busy_o        => open,
        te_err_o      => open,
        stall_err_o   => open,
        rx_ovf_o      => open,
        fsm_err_o     => ferr(i),
        rst_periph_o  => open,
        rst_chip_o    => open
      );
    dagot(i)(7) <= '0';
    process (tclk) begin
      if rising_edge(tclk) then
        if v = '1' then
          lfsr_s(i) <= to_integer(unsigned(rd));
          rcnt(i) <= rcnt(i) + 1;
        end if;
        if r = '1' then
          cnt <= cnt + 1;
        end if;
        if idone(i) = '1' and iack(i) = '1' then
          icnt(i) <= icnt(i) + 1;
        end if;
      end if;
    end process;
    -- Random interrupts while enabled
    process
      variable s1 : positive := G_SEED * 7 + i + 1;
      variable s2 : positive := 99 + i;
      variable x : real;
    begin
      uniform(s1, s2, x);
      wait for (3.0 + 60.0 * x) * 1 us;
      if ibi_run then
        wait until rising_edge(tclk);
        req <= '1';
        wait until rising_edge(tclk) and idone(i) = '1' for 400 us;
        req <= '0';
      end if;
    end process;
  end generate;

  p_cnt : process (clk)
    variable src, k : natural := 0;
  begin
    if rising_edge(clk) then
      if txr = '1' then
        txcnt <= txcnt + 1;
      end if;
      if daa_rst = '1' then
        daa <= "0001000";
      elsif dv = '1' then
        daa <= std_logic_vector(unsigned(daa) + 1);
      end if;
      if rv = '1' then
        rspn <= rspn + 1;
      end if;
      if rxv = '1' then
        crx <= crx + 1;
      end if;
      if ibv = '1' then       -- header, MDB, payload of the right length
        if ibd(8) = '1' then
          ihdr <= ihdr + 1;
          k := 0;
          src := to_integer(unsigned(ibd(7 downto 1)));
          if ibd(9) = '1' then
            ibad <= ibad + 1;
          end if;
        else
          k := k + 1;
          for i in 0 to N-1 loop
            if davld(i) = '1' and src = to_integer(unsigned(dagot(i))) then
              if (k = 1 and ibd(7 downto 0) /= sl(16#80# + i, 8))
                or (k > 1 and ibd(7 downto 0) /= sl(k - 1, 8))
                 or (ibd(9) = '1') /= (k = i + 1) then
                ibad <= ibad + 1;
              end if;
            end if;
          end loop;
        end if;
      end if;
    end if;
  end process p_cnt;

  p_main : process
    variable s1 : positive := G_SEED;
    variable s2 : positive := 4711;
    variable x : real;
    variable t, len, c0, t0, bad, st, sl0, ri0 : natural;
    variable okc : natural := 0;
    variable rdbad, wrbad, stbad, recbad : natural := 0;
    type nvv is array (0 to N-1) of natural;
    variable rpos : nvv := (others => 0);
    variable last : natural;
    impure function rnd(m : natural) return natural is
    begin
      uniform(s1, s2, x);
      return integer(floor(x * real(m)));
    end function;
    procedure cmd(op : std_logic_vector(1 downto 0); a : std_logic_vector(6 downto 0); r, h, s,
      ce : std_logic; code : natural; l : natural; chk : integer := -1) is
      variable got : natural := 0;
      variable done : boolean := false;
    begin
      cop <= op;
      caddr <= a;
      crnw <= r;
      c7e <= h;
      cstop <= s;
      cccen <= ce;
      cccc <= sl(code, 8);
      clen <= sl(l, 16);
      cv <= '1';
      loop
        wait until rising_edge(clk) for 3 ms;
        if cr = '1' then
          cv <= '0';
        end if;
        if rxv = '1' and chk >= 0 then
          if rxd /= sl(((rpos(chk) + got) * 7 + chk * 31) mod 256, 8) then
            rdbad := rdbad + 1;
          end if;
          got := got + 1;
        end if;
        exit when rv = '1' and cr = '0' and cv = '0';
      end loop;
      st := to_integer(unsigned(rst));
      if chk >= 0 then
        rpos(chk) := rpos(chk) + got;
      end if;
    end procedure;
    procedure join is
    begin
      cmd("01", "0000000", '0', '0', '1', '0', 0, 0);
    end procedure;
  begin
    sb_v.tc("TC_R01_random_traffic_seed_" & integer'image(G_SEED));
    wait for 100 ns;
    rst_n <= '1';
    wait for 1 us;
    ctl_en <= '1';
    wait for 2 us;
    join;
    sb_v.chk(st = 0 and davld = "111", "211", "three targets joined on unrelated clocks");
    ibi_run <= true;
    for k in 1 to G_RUNS loop
      t := rnd(N);
      len := 1 + rnd(24);
      c0 := txcnt;
      t0 := rcnt(t);
      if rnd(2) = 0 then
        cmd("00", dagot(t)(6 downto 0), '0', std_logic(to_unsigned(rnd(2), 1)(0)), '1', '0', 0,
          len);
        wait for 60 ns;
        if st /= 0 then
          stbad := stbad + 1;
        end if;
        if rcnt(t) /= t0 + len or lfsr_s(t) /= (txcnt - 1) mod 251 or txcnt /= c0 + len then
          wrbad := wrbad + 1;
        end if;
      else
        -- Reads start with 7'h7E: a read header without it is identical to an IBI
        -- header of the same target (user guide, limitations)
        cmd("00", dagot(t)(6 downto 0), '1', '1', '1', '0', 0, len, t);
        if st /= 0 or to_integer(unsigned(rlen)) /= len then
          stbad := stbad + 1;
        end if;
      end if;
      if rnd(4) = 0 then
        wait for rnd(20) * 1 us;
      end if;
    end loop;
    ibi_run <= false;
    wait for 500 us;
    sb_v.chk(stbad = 0, "005", "every random command succeeds");
    sb_v.chk(wrbad = 0, "104", "random write payloads intact");
    sb_v.chk(rdbad = 0, "105", "random read payloads intact");
    sb_v.chk(ibad = 0 and ihdr > 20, "217", "random interrupts intact: " & integer'image(ihdr));
    sb_v.chk(ihdr = icnt(0) + icnt(1) + icnt(2), "218", "every accepted interrupt delivered once");

    sb_v.tc("TC_R02_noise_recovery_seed_" & integer'image(G_SEED));
    for k in 1 to G_RUNS/4 loop
      t := rnd(N);
      c0 := rspn;
      cop <= "00";
      caddr <= dagot(t)(6 downto 0);
      crnw <= std_logic(to_unsigned(rnd(2), 1)(0));
      c7e <= '1';
      cstop <= '1';
      cccen <= '0';
      clen <= sl(1 + rnd(8), 16);
      cv <= '1';
      if rnd(4) = 0 then
        cccen <= '1';
        cccc <= sl(16#80# + rnd(32), 8);
      end if;
      wait until rising_edge(clk) and cr = '1' for 3 ms;
      cv <= '0';
      for j in 0 to rnd(4) loop
        wait for rnd(3000) * 1 ns;
        if rnd(3) = 0 then
          noise_scl <= '0';
        else
          noise_sda <= '0';
        end if;
        wait for (1 + rnd(120)) * 1 ns;
        noise_scl <= 'Z';
        noise_sda <= 'Z';
      end loop;
      if rspn = c0 then
        wait until rspn /= c0 for 3 ms;
      end if;
      if rspn = c0 then
        recbad := recbad + 1;
      end if;
      wait for 1 us;
      -- Documented recovery: HDR exit, target reset with full reset, new addresses
      cmd("10", "0000000", '0', '0', '1', '0', 0, 0);
      cmd("11", "0000000", '0', '0', '1', '0', 0, 0);
      cmd("11", "0000000", '0', '0', '1', '0', 0, 0);
      cmd("11", "0000000", '0', '0', '1', '0', 0, 0);
      cmd("00", "0000000", '0', '0', '1', '1', 6, 0);
      wait for 200 ns;
      daa_rst <= '1';
      wait for 20 ns;
      daa_rst <= '0';
      join;
      if davld /= "111" then
        recbad := recbad + 1;
      end if;
      cmd("00", "0001001", '1', '1', '1', '0', 0, 3);
      if st /= 0 then
        recbad := recbad + 1;
      end if;
    end loop;
    sb_v.chk(recbad = 0, "405", "bus recovered after every noise burst, failures " &
      integer'image(recbad));
    sb_v.summary("tb_random");
    stop_sim <= true;
    wait;
  end process p_main;
end architecture sim;
