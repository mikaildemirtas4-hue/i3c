--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_target.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Requirement-based tests of the target. The bus is driven by
--                a behavioral controller that shares no code with the RTL.
--                Each check names the requirement it verifies.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tb_pkg.all;

entity tb_target is
  generic (
    G_APB     : boolean  := false;
    G_CLK_KHZ : positive := 200000;
    G_VARIANT : natural  := 0      -- 0 full, 1 reduced, 2 minimum feature set
  );
end entity tb_target;

architecture sim of tb_target is
  constant T_CLK : time := 1 ms / G_CLK_KHZ;
  constant PIDA  : std_logic_vector(47 downto 0) := x"0A5B00112233";
  constant PIDB  : std_logic_vector(47 downto 0) := x"0A5B00112244";
  constant SB    : natural := 16#6B#;
  function sel(c : boolean; a, b : natural) return natural is
  begin
    if c then
      return a;
    else
      return b;
    end if;
  end function;
  constant FULL  : boolean := G_VARIANT = 0;
  constant MINI  : boolean := G_VARIANT = 2;
  constant SA    : natural := sel(MINI, 0, 16#68#);
  constant BCRA  : byte_t := sl(sel(FULL, 16#07#, sel(MINI, 16#00#, 16#02#)), 8);
  constant DCRA  : byte_t := x"C4";

  shared variable sb_v : score_t;
  signal clk, rst_n : std_logic := '0';
  signal stop_sim   : boolean := false;
  signal scl, sda   : std_logic;
  signal m_scl      : std_logic := '1';
  signal m_sda      : std_logic := 'Z';
  signal a_sda, a_oe, b_sda, b_oe : std_logic;
  signal irq, rst_periph, rst_chip : std_logic;
  signal n_periph, n_chip : natural := 0;
  signal req : host_req_t := HOST_IDLE;
  signal rsp : host_rsp_t;
  signal awaddr, araddr, paddr : byte_t;
  signal awvalid, awready, wvalid, wready, bvalid, bready : std_logic := '0';
  signal arvalid, arready, rvalid, rready, psel, penable, pwrite, pready,
    pslverr : std_logic := '0';
  signal wdata, rdata, pwdata, prdata : std_logic_vector(31 downto 0) := (others => '0');
  signal wstrb : std_logic_vector(3 downto 0);
  signal bresp, rresp : std_logic_vector(1 downto 0) := "00";
  signal b_en   : std_logic := '1';
  signal b_da   : std_logic_vector(6 downto 0);
  signal b_dav  : std_logic;
  signal b_ibi, b_hj, b_ibid, b_hjd, b_ack : std_logic := '0';
  signal xcheck : boolean := true;

  constant R_CTRL : natural := 16#08#;
  constant R_STAT : natural := 16#0C#;
  constant R_IRQ  : natural := 16#10#;
  constant R_IEN  : natural := 16#14#;
  constant R_LIM  : natural := 16#18#;
  constant R_IBI  : natural := 16#1C#;
  constant R_TX   : natural := 16#20#;
  constant R_RX   : natural := 16#24#;
  constant R_LVL  : natural := 16#28#;
  constant R_ERR  : natural := 16#2C#;
  constant R_PAY  : natural := 16#40#;
begin
  clk   <= not clk after T_CLK/2 when not stop_sim;
  scl   <= m_scl;
  sda   <= m_sda;
  sda   <= a_sda when a_oe = '1' else 'Z';
  sda   <= b_sda when b_oe = '1' else 'Z';
  sda   <= 'H';

  u_host : entity work.tb_host generic map (G_APB => G_APB)
    port map (
      clk     => clk,
      req     => req,
      rsp     => rsp,
      awaddr  => awaddr,
      awvalid => awvalid,
      awready => awready,
      wdata   => wdata,
      wstrb   => wstrb,
      wvalid  => wvalid,
      wready  => wready,
      bresp   => bresp,
      bvalid  => bvalid,
      bready  => bready,
      araddr  => araddr,
      arvalid => arvalid,
      arready => arready,
      rdata   => rdata,
      rresp   => rresp,
      rvalid  => rvalid,
      rready  => rready,
      paddr   => paddr,
      psel    => psel,
      penable => penable,
      pwrite  => pwrite,
      pwdata  => pwdata,
      pready  => pready,
      prdata  => prdata,
      pslverr => pslverr
    );

  g_dut : if G_APB generate
    dut : entity work.i3c_target_apb
      generic map (
        G_FIFO_LOG2       => 4,
        G_CLK_KHZ         => G_CLK_KHZ,
        G_SYNC_STAGES     => sel(FULL, 2, 3),
        G_FILTER_NS       => sel(FULL, 50, 0),
        G_STATIC_ADDR     => sl(SA, 7),
        G_PID             => PIDA,
        G_BCR             => BCRA,
        G_DCR             => DCRA,
        G_MWL             => 256,
        G_MRL             => 256,
        G_IBI_PAYLOAD_MAX => 4,
        G_I2C_EN          => FULL,
        G_HJ_EN           => FULL,
        G_TE6_EN          => FULL,
        G_QUIET_RECOVERY  => FULL
      )
      port map (
        clk_i        => clk,
        rst_n_i      => rst_n,
        paddr        => paddr,
        psel         => psel,
        penable      => penable,
        pwrite       => pwrite,
        pwdata       => pwdata,
        pready       => pready,
        prdata       => prdata,
        pslverr      => pslverr,
        irq_o        => irq,
        rst_periph_o => rst_periph,
        rst_chip_o   => rst_chip,
        scl_i        => scl,
        sda_i        => sda,
        sda_o        => a_sda,
        sda_oe       => a_oe
      );
  else generate
    dut : entity work.i3c_target_axil
      generic map (
        G_FIFO_LOG2       => 4,
        G_CLK_KHZ         => G_CLK_KHZ,
        G_SYNC_STAGES     => sel(FULL, 2, 3),
        G_FILTER_NS       => sel(FULL, 50, 0),
        G_STATIC_ADDR     => sl(SA, 7),
        G_PID             => PIDA,
        G_BCR             => BCRA,
        G_DCR             => DCRA,
        G_MWL             => 256,
        G_MRL             => 256,
        G_IBI_PAYLOAD_MAX => 4,
        G_I2C_EN          => FULL,
        G_HJ_EN           => FULL,
        G_TE6_EN          => FULL,
        G_QUIET_RECOVERY  => FULL
      )
      port map (
        clk_i         => clk,
        rst_n_i       => rst_n,
        s_axi_awaddr  => awaddr,
        s_axi_awvalid => awvalid,
        s_axi_awready => awready,
        s_axi_wdata   => wdata,
        s_axi_wstrb   => wstrb,
        s_axi_wvalid  => wvalid,
        s_axi_wready  => wready,
        s_axi_bresp   => bresp,
        s_axi_bvalid  => bvalid,
        s_axi_bready  => bready,
        s_axi_araddr  => araddr,
        s_axi_arvalid => arvalid,
        s_axi_arready => arready,
        s_axi_rdata   => rdata,
        s_axi_rresp   => rresp,
        s_axi_rvalid  => rvalid,
        s_axi_rready  => rready,
        irq_o         => irq,
        rst_periph_o  => rst_periph,
        rst_chip_o    => rst_chip,
        scl_i         => scl,
        sda_i         => sda,
        sda_o         => a_sda,
        sda_oe        => a_oe
      );
  end generate;

  -- Second device on the bus, used for arbitration
  u_b : entity work.i3c_target_core
    generic map (
      G_CLK_KHZ     => G_CLK_KHZ,
      G_STATIC_ADDR => sl(SB, 7),
      G_PID         => PIDB,
      G_BCR         => x"06"
    )
    port map (
      clk_i         => clk,
      rst_n_i       => rst_n,
      enable_i      => b_en,
      scl_i         => scl,
      sda_i         => sda,
      sda_o         => b_sda,
      sda_oe        => b_oe,
      rx_data_o     => open,
      rx_valid_o    => open,
      rx_ready_i    => '1',
      rx_end_o      => open,
      rx_err_o      => open,
      tx_data_i     => x"B0",
      tx_last_i     => '0',
      tx_valid_i    => '1',
      tx_ready_o    => open,
      tx_end_o      => open,
      ibi_req_i     => b_ibi,
      ibi_mdb_i     => x"BB",
      ibi_len_i     => x"00",
      ibi_payload_i => (others => '0'),
      ibi_done_o    => b_ibid,
      hj_req_i      => b_hj,
      hj_done_o     => b_hjd,
      req_ack_o     => b_ack,
      pend_int_i    => "0000",
      status_msb_i  => x"00",
      da_o          => b_da,
      da_vld_o      => b_dav,
      mwl_o         => open,
      mrl_o         => open,
      en_ibi_o      => open,
      en_hj_o       => open,
      act_state_o   => open,
      busy_o        => open,
      te_err_o      => open,
      stall_err_o   => open,
      rx_ovf_o      => open,
      fsm_err_o     => open,
      rst_periph_o  => open,
      rst_chip_o    => open
    );

  -- Push-pull drivers must never fight for longer than an edge
  p_x : process
  begin
    wait until sda = 'X';
    wait for 6 ns;
    if sda = 'X' and xcheck then
      sb_v.chk(false, "112", "SDA contention");
    end if;
  end process p_x;

  p_rst_cnt : process (clk)
  begin
    if rising_edge(clk) then
      if rst_periph = '1' then
        n_periph <= n_periph + 1;
      end if;
      if rst_chip = '1' then
        n_chip <= n_chip + 1;
      end if;
    end if;
  end process p_rst_cnt;

  p_test : process
    variable half   : time := 40 ns;      -- push-pull half period
    variable od     : time := 200 ns;     -- open-drain low time
    variable hi     : time := 40 ns;      -- high time of open-drain bits
    variable d      : std_logic_vector(31 downto 0);
    variable ack, t, b : std_logic;
    variable by     : byte_t;
    variable buf    : bytes_t(0 to 63);
    variable n      : natural;
    variable e      : std_logic;
    variable t0     : time;
    constant W : std_logic := '0';
    constant R : std_logic := '1';

    ---------------------------------------------------------------- host access
    procedure hwr(a : natural; v : std_logic_vector(31 downto 0);
      s : std_logic_vector(3 downto 0) := "1111") is
    begin
      wait until rising_edge(clk);
      req <= (sl(a, 8), v, s, '1', '0');
      wait until rising_edge(clk);
      req.wr <= '0';
      wait until rising_edge(clk) and rsp.done = '1';
      e := rsp.err;
    end procedure;
    procedure hrd(a : natural) is
    begin
      wait until rising_edge(clk);
      req <= (sl(a, 8), x"00000000", "1111", '0', '1');
      wait until rising_edge(clk);
      req.rd <= '0';
      wait until rising_edge(clk) and rsp.done = '1';
      d := rsp.rdata;
      e := rsp.err;
    end procedure;
    procedure irq_clr is
    begin
      hwr(R_IRQ, x"FFFFFFFF");
    end procedure;
    procedure tx(v : natural; last : std_logic := '0') is
    begin
      hwr(R_TX, x"00000" & "000" & last & sl(v, 8));
    end procedure;
    procedure rx_expect(v : natural; r : string; s : string) is
    begin
      hrd(R_RX);
      sb_v.chk(d = x"000000" & sl(v, 8), r, s);
    end procedure;
    procedure rx_end(err : std_logic; r : string; s : string) is
    begin
      hrd(R_RX);
      sb_v.chk(d(31) = '0' and d(9 downto 8) = err & '1', r, s);
    end procedure;
    procedure rx_none(r : string; s : string) is
    begin
      hrd(R_RX);
      sb_v.chk(d(31) = '1', r, s);
    end procedure;
    procedure irq_expect(bitn : natural; r : string; s : string) is
    begin
      hrd(R_IRQ);
      sb_v.chk(d(bitn) = '1', r, s);
    end procedure;

    ---------------------------------------------------------------- bus primitives
    -- Every primitive except START begins just after SCL fell and ends with an SCL fall
    procedure start is
    begin
      m_sda <= '0';
      wait for hi;
      m_scl <= '0';
    end procedure;
    procedure sr is
    begin
      wait for 5 ns;
      m_sda <= 'Z';
      wait for od - 5 ns;
      m_scl <= '1';
      wait for hi;
      m_sda <= '0';
      wait for hi;
      m_scl <= '0';
      end procedure;
    procedure stop is
    begin
      wait for 5 ns;
      m_sda <= '0';
      wait for od - 5 ns;
      m_scl <= '1';
      wait for hi;
      m_sda <= 'Z';
      wait for 200 ns;
      end procedure;
    procedure tx_od(v : std_logic) is
    begin
      wait for 5 ns;
      if v = '0' then
        m_sda <= '0';
      else
        m_sda <= 'Z';
      end if;
      wait for od - 5 ns;
      m_scl <= '1';
      wait for hi;
      m_scl <= '0';
    end procedure;
    procedure tx_pp(v : std_logic) is
    begin
      wait for 5 ns;
      m_sda <= v;
      wait for half - 5 ns;
      m_scl <= '1';
      wait for half;
      m_scl <= '0';
    end procedure;
    -- SDA must be valid 3 ns before SCL rises
    procedure rx_bit(lo : time; h : time) is
    begin
      wait for 5 ns;
      m_sda <= 'Z';
      wait for lo - 8 ns;
      b := to_x01(sda);
      wait for 3 ns;
      m_scl <= '1';
      wait for h;
      m_scl <= '0';
      end procedure;
    -- Acknowledge followed by controller data: SDA is taken over at the rising edge
    procedure ack_hand is
    begin
      wait for 5 ns;
      m_sda <= 'Z';
      wait for od - 5 ns;
      ack := not to_x01(sda);
      m_scl <= '1';
      if ack = '1' then
        m_sda <= '0';
      end if;
      wait for hi;
      m_scl <= '0';
      end procedure;
    procedure ack_rx is
    begin
      rx_bit(od, hi);
      ack := not b;
    end procedure;
    procedure hdr(a : natural; rnw : std_logic) is
      variable v : byte_t;
    begin
      v := sl(a, 7) & rnw;
      for i in 7 downto 0 loop
        tx_od(v(i));
      end loop;
      if rnw = '0' then
        ack_hand;
      else
        ack_rx;
      end if;
    end procedure;
    procedure wbyte(v : byte_t; flip : std_logic := '0') is
    begin
      for i in 7 downto 0 loop
        tx_pp(v(i));
      end loop;
      tx_pp((not (xor v)) xor flip);
    end procedure;
    -- T = '0': the controller keeps SDA low. T = '1' and abort: repeated START
    procedure rbyte(abort : boolean := false) is
    begin
      for i in 7 downto 0 loop
        rx_bit(half, half);
        by(i) := b;
      end loop;
      wait for 5 ns;
      m_sda <= 'Z';
      wait for half - 8 ns;
      t := to_x01(sda);
      wait for 3 ns;
      m_scl <= '1';
      if t = '0' then
        m_sda <= '0';
        wait for half;
      elsif abort then
        wait for hi;
        m_sda <= '0';
        wait for hi;
      else
        wait for half;
      end if;
      m_scl <= '0';
    end procedure;
    -- S, 7'h7E/W
    procedure s7e is
    begin
      start;
      hdr(16#7E#, W);
    end procedure;
    procedure sr7e is
    begin
      sr;
      hdr(16#7E#, W);
    end procedure;
    -- 7'h7E/W, CCC code (direct codes: Sr, address)
    procedure ccc(code : natural) is
    begin
      s7e;
      wbyte(sl(code, 8));
    end procedure;
    procedure dget(code : natural; a : natural) is
    begin
      ccc(code);
      sr;
      hdr(a, R);
      n := 0;
      if ack = '1' then
        loop
          rbyte;
          buf(n) := by;
          n := n + 1;
          exit when t = '0' or n = 60;
        end loop;
      end if;
      stop;
    end procedure;
    procedure dset1(code : natural; a : natural; v : natural) is
    begin
      ccc(code);
      sr;
      hdr(a, W);
      if ack = '1' then
        wbyte(sl(v, 8));
      end if;
      stop;
    end procedure;
    procedure daa_read is
    begin
      for i in 0 to 7 loop
        for k in 7 downto 0 loop
          rx_bit(od, hi);
          buf(i)(k) := b;
        end loop;
      end loop;
    end procedure;
    procedure daa_addr(a : natural; flip : std_logic := '0') is
      variable v : std_logic_vector(6 downto 0);
    begin
      v := sl(a, 7);
      for i in 6 downto 0 loop
        tx_od(v(i));
      end loop;
      tx_od((not (xor v)) xor flip);
      ack_rx;
    end procedure;
    procedure exit_pat is
    begin
      wait for 5 ns;
      m_sda <= '1';
      wait for 40 ns;
      for i in 1 to 4 loop
        m_sda <= '0';
        wait for 40 ns;
        if i /= 4 then
          m_sda <= '1';
          wait for 40 ns;
        end if;
      end loop;
      stop;
    end procedure;
    procedure trst_pat(edges : natural := 14; via_scl : boolean := false) is
    begin
      wait for 5 ns;
      m_sda <= '1';
      wait for 40 ns;
      for i in 1 to edges loop
        m_sda <= not m_sda;
        wait for 40 ns;
      end loop;
      m_scl <= '1';
      wait for 40 ns;
      m_sda <= '0';
      wait for 40 ns;
      if via_scl then
        m_scl <= '0';
        wait for 40 ns;
        m_scl <= '1';
        wait for 40 ns;
      end if;
      m_sda <= 'Z';
      wait for 200 ns;
    end procedure;
    -- Legacy I2C with 400 kHz timing
    procedure i2c_wr(v : byte_t) is
    begin
      for i in 7 downto 0 loop
        tx_od(v(i));
      end loop;
      ack_rx;
    end procedure;
    procedure i2c_rd(nack : std_logic) is
    begin
      for i in 7 downto 0 loop
        rx_bit(od, hi);
        by(i) := b;
      end loop;
      tx_od(nack);
    end procedure;
    procedure slow is
    begin
      od := 1300 ns;
      hi := 700 ns;
    end procedure;
    procedure fast is
    begin
      od := 200 ns;
      hi := 40 ns;
    end procedure;
    procedure restart_dut(en : std_logic := '1') is
    begin
      rst_n <= '0';
      m_scl <= '1';
      m_sda <= 'Z';
      wait for 100 ns;
      wait until falling_edge(clk);
      rst_n <= '1';
      wait for 100 ns;
      hwr(R_CTRL, x"0000000" & "000" & en);
      wait for 1500 ns;
    end procedure;
    procedure open_i3c is      -- first header, slow enough for the spike filter
    begin
      slow;
      s7e;
      fast;
      stop;
    end procedure;
    procedure to_da(a : natural) is
    begin
      restart_dut;
      open_i3c;
      dset1(16#87#, SA, a*2);
      wait for 1200 ns;
      irq_clr;
    end procedure;
    -- Wait until a target pulls SDA low, then clock its header out
    procedure serve(limit : time; accept : std_logic) is
    begin
      by := x"00";
      ack := '0';
      if to_x01(sda) = '1' then
        wait until to_x01(sda) = '0' for limit;
      end if;
      if to_x01(sda) = '1' then
        return;
      end if;
      wait for 100 ns;
      m_scl <= '0';
      for i in 7 downto 0 loop
        rx_bit(od, hi);
        by(i) := b;
      end loop;
      tx_od(not accept);
      ack := accept;
    end procedure;
    procedure force_state(code : std_logic_vector(5 downto 0)) is
      alias state_q is
        <<signal .tb_target.g_dut.dut.u_regs.u_core.state_q : std_logic_vector(5 downto 0)>>;
    begin
      state_q <= force code;
      wait until rising_edge(clk);
      state_q <= release;
    end procedure;
    procedure force_cnt(hold : boolean) is
      alias cnt_q is
        <<signal .tb_target.g_dut.dut.u_regs.u_core.cnt_q : unsigned(15 downto 0)>>;
    begin
      if hold then
        cnt_q <= force x"FFFF";
      else
        cnt_q <= release;
      end if;
    end procedure;
    procedure force_err(hold : boolean) is
      alias err_cnt_q is
        <<signal .tb_target.g_dut.dut.u_regs.err_cnt_q : unsigned(15 downto 0)>>;
    begin
      if hold then
        err_cnt_q <= force x"FFFF";
      else
        err_cnt_q <= release;
      end if;
    end procedure;
    variable np, nc : natural;
    variable code6 : std_logic_vector(5 downto 0);
  begin
    ------------------------------------------------------------------------
    sb_v.tc("TC_T01_reset_and_registers");
    wait for 20 ns;
    sb_v.chk(a_oe = '0' and irq = '0' and rst_periph = '0' and rst_chip = '0', "002",
      "outputs passive in reset");
    rst_n <= '1';
    wait for 100 ns;
    hrd(16#00#);
    sb_v.chk(d = x"49334354" and e = '0', "308", "ID");
    hrd(16#04#);
    sb_v.chk(d = x"00010000", "308", "VERSION");
    hrd(16#30#);
    sb_v.chk(d = PIDA(31 downto 0), "006", "PID low from generic");
    hrd(16#34#);
    sb_v.chk(d = x"0000" & PIDA(47 downto 32), "006", "PID high from generic");
    hrd(16#38#);
    sb_v.chk(d = "000000000" & sl(SA, 7) & DCRA & BCRA, "006", "address, DCR, BCR from generics");
    hrd(R_LIM);
    sb_v.chk(d = x"01000100", "006", "MWL and MRL from generics");
    hrd(R_CTRL);
    sb_v.chk(d = x"00000000", "309", "disabled after reset");
    for i in 0 to 14 loop
      if i <= 1 or i = 3 or i = 6 or i = 9 or i = 10 or i >= 12 then
        hwr(4*i, x"FFFFFFFF");
        sb_v.chk(e = '1', "302", "write to read-only register refused");
      end if;
    end loop;
    hrd(16#3C#);
    sb_v.chk(e = '1', "302", "unmapped read refused");
    hwr(16#44#, x"0"&x"0000000");
    sb_v.chk(e = '1', "302", "unmapped write refused");
    hrd(16#FC#);
    sb_v.chk(e = '1', "302", "unmapped read refused, last word");
    hwr(R_IBI, x"5A03225A");
    hrd(R_IBI);
    sb_v.chk(d = x"5A03225A", "300", "IBI_CFG read back");
    hwr(R_IBI, x"A500DDA5");
    hrd(R_IBI);
    sb_v.chk(d = x"A500DDA5", "300", "IBI_CFG read back, inverted");
    hwr(R_PAY, x"12345678");
    hrd(R_PAY);
    sb_v.chk(d = x"12345678" and e = '0', "300", "payload read back");
    hwr(R_IEN, x"FFFFFFFF");
    hrd(R_IEN);
    sb_v.chk(d = x"0001FFFF", "304", "IRQ_ENABLE read back");
    hwr(R_IEN, x"00000000");
    if not G_APB then
      hwr(R_PAY, x"FFFFFFFF", "0111");
      sb_v.chk(e = '1', "303", "partial write refused");
      hrd(R_PAY);
      sb_v.chk(d = x"12345678", "303", "partial write has no effect");
    else
      sb_v.chk(true, "301", "register access over APB");
    end if;
    hrd(R_RX);
    sb_v.chk(d = x"80000000" and e = '0', "306", "empty RXDATA");
    for i in 0 to 15 loop
      tx(i);
      sb_v.chk(e = '0', "305", "TX FIFO accepts byte");
    end loop;
    tx(99);
    sb_v.chk(e = '1', "305", "write to full TX FIFO refused");
    hrd(R_STAT);
    sb_v.chk(d(13) = '1' and d(14) = '0', "305", "TX_FULL");
    hrd(R_LVL);
    sb_v.chk(d = x"00100000", "305", "TX level 16");
    hwr(R_CTRL, x"00000008");
    hrd(R_LVL);
    sb_v.chk(d = x"00000000", "307", "TX flush");

    sb_v.tc("TC_T02_disabled");
    wait for 2 us;
    slow;
    s7e;
    sb_v.chk(a_oe = '0', "309", "no ACK while disabled");
    stop;
    b_en <= '0';

    if MINI then
      -- No static address, no IBI, no TE6 monitor
      sb_v.tc("TC_T90_minimum_features");
      restart_dut;
      open_i3c;
      ccc(16#29#);
      stop;
      hrd(R_STAT);
      sb_v.chk(d(7) = '0', "123", "SETAASA without a static address ignored");
      dset1(16#87#, 0, 16#12#*2);
      sb_v.chk(ack = '0', "006", "SETDASA to address 00 refused");
      s7e;
      sr;
      hdr(0, W);
      sb_v.chk(ack = '0', "006", "write to address 00 refused");
      stop;
      ccc(16#07#);
      sr;
      hdr(16#7E#, R);
      daa_read;
      daa_addr(16#2A#);
      stop;
      hrd(R_STAT);
      sb_v.chk(d(7 downto 0) = x"AA", "120", "address from ENTDAA");
      hwr(R_CTRL, x"00000003");
      wait for 5 us;
      sb_v.chk(a_oe = '0' and to_x01(sda) = '1', "006", "no request without BCR bit 1");
      hwr(R_CTRL, x"00000009");
      irq_clr;
      tx(16#FF#);
      tx(16#FF#);
      s7e;
      sr;
      hdr(16#2A#, R);
      sb_v.chk(ack = '1', "105", "read accepted");
      rx_bit(half, half);
      xcheck <= false;
      wait for 5 ns;
      m_sda <= '0';
      wait for half;
      m_scl <= '1';
      wait for half;
      m_scl <= '0';
      wait for 60 ns;
      m_sda <= 'Z';
      sb_v.chk(a_oe = '1', "006", "goes on driving without the TE6 monitor");
      hrd(R_IRQ);
      sb_v.chk(d(14) = '0', "006", "no TE6 flag");
      sb_v.summary("tb_target");
      stop_sim <= true;
      wait;
    end if;

    if FULL then
      ----------------------------------------------------------------------
      sb_v.tc("TC_T03_legacy_i2c");
      restart_dut;
      slow;
      start;
      hdr_i2c : for i in 7 downto 0 loop
        tx_od(sl(SA*2, 8)(i));
      end loop;
      ack_rx;
      sb_v.chk(ack = '1', "101", "static address acknowledged");
      i2c_wr(x"12");
      sb_v.chk(ack = '1', "101", "data acknowledged");
      i2c_wr(x"ED");
      stop;
      rx_expect(16#12#, "101", "first byte");
      rx_expect(16#ED#, "101", "second byte");
      rx_end('0', "101", "end of message");
      irq_expect(0, "304", "RX_MSG flag");
      irq_clr;
      hrd(R_IRQ);
      sb_v.chk(d = x"00000000", "304", "flags cleared");
      tx(16#A7#);
      tx(16#5C#);
      start;
      hdr(SA, R);
      sb_v.chk(ack = '1', "102", "read acknowledged");
      i2c_rd('0');
      sb_v.chk(by = x"A7", "102", "first read byte");
      i2c_rd('0');
      sb_v.chk(by = x"5C", "102", "second read byte");
      i2c_rd('1');
      sb_v.chk(by = x"FF", "102", "FF after the last byte");
      stop;
      irq_expect(1, "102", "TX_END flag");
      start;
      hdr(SA, R);
      sb_v.chk(ack = '0', "108", "I2C read without data refused");
      stop;
      start;
      hdr(SA + 1, R);
      sb_v.chk(ack = '0', "113", "other address ignored");
      stop;
      -- Spikes shorter than 50 ns are invisible
      sb_v.tc("TC_T04_spike_filter");
      irq_clr;
      start;
      hdr(SA, W);
      wait for 200 ns;
      m_scl <= '1';
      wait for 40 ns;
      m_scl <= '0';
      wait for 200 ns;
      i2c_wr(x"3C");
      wait for 100 ns;
      m_sda <= '0';
      wait for 100 ns;
      m_scl <= '1';
      wait for 300 ns;
      m_sda <= 'Z';
      wait for 30 ns;
      m_sda <= '0';
      wait for 300 ns;
      m_sda <= 'Z';
      wait for 300 ns;
      rx_expect(16#3C#, "009", "byte with SCL spike");
      rx_end('0', "009", "one end only");
      rx_none("009", "SDA spike is no STOP");
      -- I2C write to a full FIFO
      sb_v.tc("TC_T05_i2c_backpressure");
      irq_clr;
      start;
      hdr(SA, W);
      for i in 0 to 14 loop
        i2c_wr(sl(i, 8));
      end loop;
      sb_v.chk(ack = '1', "109", "fifteenth byte accepted");
      i2c_wr(x"55");
      sb_v.chk(ack = '0', "109", "byte without room refused");
      stop;
      irq_expect(5, "109", "RX_OVF flag");
      hwr(R_CTRL, x"00000011");
      rx_none("307", "RX flush");
    else
      sb_v.tc("TC_T06_reduced_i2c_off");
      restart_dut;
      slow;
      start;
      hdr(SA, W);
      sb_v.chk(ack = '0', "101", "I2C mode removed by generic");
      stop;
    end if;

    ------------------------------------------------------------------------
    sb_v.tc("TC_T10_entdaa");
    b_en <= '1';
    restart_dut;
    open_i3c;
    irq_clr;
    ccc(16#07#);
    sr;
    hdr(16#7E#, R);
    sb_v.chk(ack = '1', "120", "7E/R acknowledged");
    daa_read;
    sb_v.chk(buf(0) & buf(1) & buf(2) & buf(3) & buf(4) & buf(5) = PIDA, "120", "lowest PID wins");
    sb_v.chk(buf(6) = BCRA and buf(7) = DCRA, "120", "BCR and DCR follow");
    daa_addr(16#31#);
    sb_v.chk(ack = '1', "120", "address acknowledged");
    wait for 8*T_CLK;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = '1' & sl(16#31#, 7), "120", "address stored");
    sr;
    hdr(16#7E#, R);
    sb_v.chk(ack = '1', "121", "loser takes part again");
    daa_read;
    sb_v.chk(buf(5) = PIDB(7 downto 0), "121", "second PID");
    daa_addr(16#30#);
    sr;
    hdr(16#7E#, R);
    sb_v.chk(ack = '0', "120", "nobody left");
    stop;
    sb_v.chk(b_da = sl(16#30#, 7) and b_dav = '1', "121", "loser gets the second address");
    irq_expect(4, "120", "DA_CHANGE flag");

    sb_v.tc("TC_T11_entdaa_errors");
    b_en <= '0';
    ccc(16#06#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"00", "125", "RSTDAA clears the address");
    irq_clr;
    ccc(16#07#);
    sr;
    hdr(16#7E#, R);
    daa_read;
    daa_addr(16#31#, '1');
    sb_v.chk(ack = '0', "153", "wrong parity refused");
    irq_expect(11, "153", "TE3 flag");
    sr;
    hdr(16#7E#, R);
    sb_v.chk(ack = '1', "153", "takes part again");
    daa_read;
    daa_addr(16#7E#);
    sb_v.chk(ack = '0', "126", "reserved address refused");
    sr;
    hdr(16#15#, W);
    sb_v.chk(ack = '0', "154", "wrong header during ENTDAA refused");
    irq_expect(12, "154", "TE4 flag");
    sr;
    hdr(16#7E#, W);
    sb_v.chk(ack = '0', "154", "7E/W during ENTDAA refused");
    irq_expect(12, "154", "TE4 flag after 7E/W");
    sr;
    hdr(16#7E#, R);
    sb_v.chk(ack = '1', "154", "recovers at the next 7E/R");
    daa_read;
    daa_addr(16#22#);
    sb_v.chk(ack = '1', "154", "address accepted after errors");
    stop;
    s7e;
    sb_v.chk(ack = '1', "120", "STOP leaves ENTDAA");
    wbyte(x"06");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7) = '0', "125", "RSTDAA after ENTDAA");
    -- Address phase cut off by a STOP
    ccc(16#07#);
    sr;
    hdr(16#7E#, R);
    for i in 1 to 4 loop
      rx_bit(od, hi);
    end loop;
    stop;
    s7e;
    sb_v.chk(ack = '1', "008", "STOP inside ENTDAA recovers");
    stop;

    sb_v.tc("TC_T12_static_assignment");
    dset1(16#87#, SA, 16#7C#*2);
    hrd(R_STAT);
    sb_v.chk(d(7) = '0', "126", "SETDASA with reserved address ignored");
    dset1(16#87#, SA+1, 16#12#*2);
    sb_v.chk(ack = '0', "122", "SETDASA to another device ignored");
    dset1(16#87#, SA, 16#12#*2);
    sb_v.chk(ack = '1', "122", "SETDASA acknowledged");
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"92", "122", "SETDASA address stored");
    dset1(16#87#, SA, 16#13#*2);
    sb_v.chk(ack = '0', "122", "SETDASA ignored once assigned");
    dset1(16#88#, 16#12#, 16#45#*2);
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"C5", "124", "SETNEWDA changes the address");
    dset1(16#88#, 16#45#, 16#00#);
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"C5", "126", "SETNEWDA with reserved address ignored");
    s7e;
    sr;
    hdr(SA, W);
    sb_v.chk(ack = '0', "103", "static address off once assigned");
    stop;
    ccc(16#29#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"C5", "123", "SETAASA ignored once assigned");
    ccc(16#06#);
    stop;
    ccc(16#29#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = '1' & sl(SA, 7), "123", "SETAASA takes the static address");

    ------------------------------------------------------------------------
    sb_v.tc("TC_T20_private_write");
    to_da(16#2A#);
    s7e;
    sb_v.chk(ack = '1', "100", "7E/W acknowledged");
    sr;
    hdr(16#2A#, W);
    sb_v.chk(ack = '1', "104", "address acknowledged");
    wbyte(x"00");
    wbyte(x"FF");
    wbyte(x"A5");
    stop;
    rx_expect(0, "104", "byte 00");
    rx_expect(255, "104", "byte FF");
    rx_expect(16#A5#, "104", "byte A5");
    rx_end('0', "104", "end of message");
    rx_none("104", "nothing else");
    start;
    hdr(16#2A#, W);
    sb_v.chk(ack = '1', "104", "without 7E header");
    wbyte(x"77");
    sr;
    hdr(16#2A#, W);
    wbyte(x"78");
    stop;
    rx_expect(16#77#, "104", "message 1");
    rx_end('0', "104", "repeated START ends message 1");
    rx_expect(16#78#, "104", "message 2");
    rx_end('0', "104", "message 2 ends");
    s7e;
    sr;
    hdr(16#2B#, W);
    sb_v.chk(ack = '0', "113", "other address ignored");
    wbyte(x"11");
    stop;
    rx_none("113", "foreign data ignored");
    -- SDA must be free during SCL high of the acknowledge
    s7e;
    sr;
    for i in 7 downto 0 loop
      tx_od(sl(16#54#, 8)(i));
    end loop;
    wait for 5 ns;
    m_sda <= 'Z';
    wait for od;
    sb_v.chk(to_x01(sda) = '0', "112", "ACK driven");
    m_scl <= '1';
    m_sda <= '0';
    wait for 5*T_CLK + 3 ns;
    sb_v.chk(a_oe = '0', "112", "ACK released while SCL is high");
    wait for 40 ns;
    m_scl <= '0';
    stop;
    rx_end('0', "104", "empty message");
    -- Random lengths and data at full speed
    sb_v.tc("TC_T21_write_burst");
    for k in 1 to 12 loop
      s7e;
      sr;
      hdr(16#2A#, W);
      for i in 0 to k loop
        wbyte(sl((k*37 + i*91) mod 256, 8));
      end loop;
      stop;
      for i in 0 to k loop
        rx_expect((k*37 + i*91) mod 256, "005", "burst byte");
      end loop;
      rx_end('0', "005", "burst end");
    end loop;

    sb_v.tc("TC_T22_write_errors");
    irq_clr;
    s7e;
    sr;
    hdr(16#2A#, W);
    wbyte(x"31");
    wbyte(x"32", '1');
    wbyte(x"33");
    stop;
    rx_expect(16#31#, "152", "byte before the error");
    rx_end('1', "152", "message marked damaged");
    rx_none("152", "bytes after the error dropped");
    irq_expect(10, "152", "TE2 flag");
    hrd(R_ERR);
    sb_v.chk(d /= x"00000000", "404", "error counter");
    hwr(R_ERR, x"00000000");
    hrd(R_ERR);
    sb_v.chk(d = x"00000000", "404", "error counter cleared");
    s7e;
    sr;
    hdr(16#2A#, W);
    for i in 0 to 16 loop
      wbyte(sl(i, 8));
    end loop;
    stop;
    irq_expect(5, "109", "RX_OVF flag");
    s7e;
    sr;
    hdr(16#2A#, W);
    sb_v.chk(ack = '0', "109", "write refused while full");
    stop;
    for i in 0 to 14 loop
      rx_expect(i, "109", "stored byte intact");
    end loop;
    rx_end('1', "109", "overflow marked");
    ccc(16#89#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"08");
    stop;
    irq_clr;
    s7e;
    sr;
    hdr(16#2A#, W);
    for i in 0 to 8 loop
      wbyte(sl(i+1, 8));
    end loop;
    stop;
    for i in 0 to 7 loop
      rx_expect(i+1, "110", "byte within MWL");
    end loop;
    rx_end('1', "110", "MWL overrun marked");

    ------------------------------------------------------------------------
    sb_v.tc("TC_T30_private_read");
    irq_clr;
    s7e;
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '0', "108", "read without data refused");
    stop;
    tx(16#C3#);
    tx(16#3C#);
    tx(16#81#, '1');
    s7e;
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '1', "105", "read acknowledged");
    rbyte;
    sb_v.chk(by = x"C3" and t = '1', "105", "byte 1, T=1");
    rbyte;
    sb_v.chk(by = x"3C" and t = '1', "105", "byte 2, T=1");
    rbyte;
    sb_v.chk(by = x"81" and t = '0', "106", "last byte, T=0");
    stop;
    irq_expect(1, "105", "TX_END flag");
    tx(16#55#);
    s7e;
    sr;
    hdr(16#2A#, R);
    rbyte;
    sb_v.chk(by = x"55" and t = '0', "106", "T=0 when the FIFO runs empty");
    stop;
    for i in 0 to 5 loop
      tx(16#10# + i);
    end loop;
    s7e;
    sr;
    hdr(16#2A#, R);
    rbyte;
    rbyte(true);
    sb_v.chk(by = x"11" and t = '1', "107", "byte before abort");
    hdr(16#2A#, R);
    sb_v.chk(ack = '1', "107", "header after abort");
    rbyte;
    sb_v.chk(by = x"12", "107", "no byte lost by the abort");
    rbyte(true);
    stop;
    s7e;
    sr;
    hdr(16#2A#, R);
    rbyte;
    sb_v.chk(by = x"14", "107", "stream continues");
    rbyte;
    sb_v.chk(by = x"15" and t = '0', "107", "stream ends");
    stop;
    ccc(16#8A#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"03");
    stop;
    for i in 0 to 4 loop
      tx(16#20# + i);
    end loop;
    s7e;
    sr;
    hdr(16#2A#, R);
    rbyte;
    rbyte;
    sb_v.chk(t = '1', "111", "below MRL");
    rbyte;
    sb_v.chk(t = '0', "111", "MRL ends the read");
    stop;
    hwr(R_CTRL, x"00000009");

    sb_v.tc("TC_T32_no_limit");
    ccc(16#89#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"00");
    stop;
    ccc(16#8A#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"00");
    stop;
    irq_clr;
    s7e;
    sr;
    hdr(16#2A#, W);
    wbyte(x"01");
    force_cnt(true);
    wbyte(x"02");
    wbyte(x"03");
    stop;
    force_cnt(false);
    rx_expect(1, "110", "MWL 0: byte 1");
    rx_expect(2, "110", "MWL 0: byte 65535");
    rx_expect(3, "110", "MWL 0: beyond the counter range");
    rx_end('0', "110", "MWL 0: no overrun");
    for i in 0 to 2 loop
      tx(16#70# + i);
    end loop;
    s7e;
    sr;
    hdr(16#2A#, R);
    rbyte;
    force_cnt(true);
    rbyte;
    sb_v.chk(t = '1', "111", "MRL 0: no limit");
    rbyte;
    sb_v.chk(by = x"72" and t = '0', "111", "MRL 0: beyond the counter range");
    stop;
    force_cnt(false);

    sb_v.tc("TC_T31_read_stall_and_monitor");
    irq_clr;
    tx(16#00#);
    tx(16#00#);
    s7e;
    sr;
    hdr(16#2A#, R);
    for i in 1 to 3 loop
      rx_bit(half, half);
    end loop;
    wait for 90 us;
    sb_v.chk(a_oe = '1', "160", "still driving after 90 us");
    wait for 15 us;
    sb_v.chk(a_oe = '0', "160", "SDA released after 100 us");
    stop;
    irq_expect(6, "160", "STALL flag");
    hwr(R_CTRL, x"00000009");
    irq_clr;
    if FULL then
      tx(16#FF#);
      tx(16#FF#);
      s7e;
      sr;
      hdr(16#2A#, R);
      rx_bit(half, half);
      xcheck <= false;
      wait for 5 ns;
      m_sda <= '0';
      wait for half;
      m_scl <= '1';
      wait for half;
      m_scl <= '0';
      wait for 60 ns;
      m_sda <= 'Z';
      sb_v.chk(a_oe = '0', "156", "stops driving after a mismatch");
      stop;
      xcheck <= true;
      irq_expect(14, "156", "TE6 flag");
      hwr(R_CTRL, x"00000009");
    end if;

    ------------------------------------------------------------------------
    sb_v.tc("TC_T40_get_ccc");
    to_da(16#2A#);
    dget(16#8D#, 16#2A#);
    sb_v.chk(n = 6 and buf(0)&buf(1)&buf(2)&buf(3)&buf(4)&buf(5) = PIDA, "134", "GETPID");
    dget(16#8E#, 16#2A#);
    sb_v.chk(n = 1 and buf(0) = BCRA, "134", "GETBCR");
    dget(16#8F#, 16#2A#);
    sb_v.chk(n = 1 and buf(0) = DCRA, "134", "GETDCR");
    dget(16#8B#, 16#2A#);
    sb_v.chk(n = 2 and buf(0)&buf(1) = x"0100", "132", "GETMWL default");
    dget(16#8C#, 16#2A#);
    sb_v.chk(n = sel(FULL, 3, 2) and buf(0)&buf(1) = x"0100" and (not FULL or buf(2) = x"05"),
      "133", "GETMRL default");
    ccc(16#09#);
    wbyte(x"01");
    wbyte(x"23");
    stop;
    dget(16#8B#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0123", "132", "SETMWL broadcast");
    ccc(16#0A#);
    wbyte(x"02");
    wbyte(x"34");
    wbyte(x"03");
    stop;
    dget(16#8C#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0234" and (not FULL or buf(2) = x"03"), "133", "SETMRL broadcast");
    ccc(16#8A#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"40");
    wbyte(x"02");
    stop;
    dget(16#8C#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0040" and (not FULL or buf(2) = x"02"), "133", "SETMRL direct");
    ccc(16#89#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"AA");
    stop;
    dget(16#8B#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0123", "132", "incomplete SETMWL has no effect");
    ccc(16#09#);
    for i in 0 to 9 loop
      wbyte(sl(16#01# + 16#22#*i, 8));
    end loop;
    stop;
    dget(16#8B#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0123", "132", "surplus SETMWL bytes ignored");
    ccc(16#0A#);
    wbyte(x"00");
    wbyte(x"40");
    wbyte(x"02");
    wbyte(x"77");
    stop;
    dget(16#8C#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0040", "133", "surplus SETMRL bytes ignored");
    hwr(R_IBI, x"E70B0000");
    ccc(16#04#);
    stop;
    dget(16#90#, 16#2A#);
    sb_v.chk(n = 2 and buf(0) = x"E7" and buf(1) = x"8B", "135",
      "GETSTATUS activity state and pending interrupt");
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "10", "131", "ENTAS2 broadcast");
    ccc(16#85#);
    sr;
    hdr(16#2A#, W);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "11", "131", "ENTAS3 direct");
    ccc(16#83#);
    sr;
    hdr(16#2A#, W);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "01", "131", "ENTAS1 direct");
    ccc(16#02#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "00", "131", "ENTAS0 broadcast");
    ccc(16#03#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "01", "131", "ENTAS1 broadcast");
    ccc(16#05#);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "11", "131", "ENTAS3 broadcast");
    ccc(16#84#);
    sr;
    hdr(16#2A#, W);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "10", "131", "ENTAS2 direct");
    ccc(16#82#);
    sr;
    hdr(16#2A#, W);
    stop;
    hrd(R_STAT);
    sb_v.chk(d(11 downto 10) = "00", "131", "ENTAS0 direct");
    dget(16#94#, 16#2A#);
    if FULL then
      sb_v.chk(n = 2 and buf(0) = x"00" and buf(1) = x"38", "136", "GETMXDS");
    else
      sb_v.chk(n = 0, "136", "GETMXDS refused without speed limit");
    end if;
    dget(16#95#, 16#2A#);
    sb_v.chk(n = 3 and buf(0)&buf(1)&buf(2) = x"000100", "137", "GETCAPS");
    dget(16#91#, 16#2A#);
    sb_v.chk(ack = '0', "139", "GETACCCR refused");
    dget(16#99#, 16#2A#);
    sb_v.chk(ack = '0', "139", "GETXTIME refused");
    ccc(16#28#);
    wbyte(x"DF");
    stop;
    ccc(16#0B#);
    wbyte(x"00");
    stop;
    s7e;
    sb_v.chk(ack = '1', "139", "unsupported broadcast ignored");
    stop;
    ccc(16#90#);
    wbyte(x"91");
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '0', "139", "unsupported defining byte refused");
    stop;
    -- Two GETs to different targets in one frame
    ccc(16#8F#);
    sr;
    hdr(16#2B#, R);
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '1', "134", "second address of a direct CCC");
    rbyte;
    sb_v.chk(by = DCRA, "134", "GETDCR as second address");
    sr7e;
    wbyte(x"8E");
    sr;
    hdr(16#2A#, R);
    rbyte;
    sb_v.chk(by = BCRA, "134", "next CCC after repeated START");
    stop;

    sb_v.tc("TC_T41_events");
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "11", "130", "events enabled by default");
    ccc(16#01#);
    wbyte(x"09");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "00", "130", "DISEC broadcast");
    ccc(16#00#);
    wbyte(x"00");
    wbyte(x"09");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "00", "130", "surplus ENEC byte ignored");
    ccc(16#80#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"01");
    stop;
    ccc(16#01#);
    wbyte(x"00");
    wbyte(x"09");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "01", "130", "ENEC direct, interrupt");
    ccc(16#00#);
    wbyte(x"08");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "11", "130", "ENEC broadcast, Hot-Join");
    ccc(16#81#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"08");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "01", "130", "DISEC direct, Hot-Join");
    ccc(16#01#);
    wbyte(x"01");
    stop;
    ccc(16#01#);
    wbyte(x"08");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(9 downto 8) = "00", "130", "DISEC leaves a disabled event disabled");
    ccc(16#00#);
    wbyte(x"01");
    stop;

    sb_v.tc("TC_T42_ccc_errors");
    irq_clr;
    ccc(16#8D#);
    sr;
    hdr(16#2A#, W);
    sb_v.chk(ack = '0', "155", "GET with write direction refused");
    stop;
    irq_expect(13, "155", "TE5 flag");
    irq_clr;
    ccc(16#89#);
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '0', "155", "SET with read direction refused");
    stop;
    irq_expect(13, "155", "TE5 flag");
    dget(16#90#, 16#2A#);
    sb_v.chk(buf(1)(5) = '1', "135", "protocol error reported");
    dget(16#90#, 16#2A#);
    sb_v.chk(buf(1)(5) = '0', "135", "protocol error cleared by GETSTATUS");
    irq_clr;
    ccc(16#89#);
    sr;
    hdr(16#2A#, W);
    wbyte(x"00");
    wbyte(x"77", '1');
    stop;
    dget(16#8B#, 16#2A#);
    sb_v.chk(buf(0)&buf(1) = x"0123", "152", "SETMWL with parity error has no effect");
    irq_expect(10, "152", "TE2 flag in CCC");
    irq_clr;
    s7e;
    wbyte(x"06", '1');
    irq_expect(9, "151", "TE1 flag");
    sr;
    hdr(16#7E#, W);
    sb_v.chk(ack = '0', "151", "silent after TE1");
    stop;
    s7e;
    sb_v.chk(ack = '0', "151", "a STOP does not recover TE1");
    exit_pat;
    s7e;
    sb_v.chk(ack = '1', "151", "HDR Exit Pattern recovers TE1");
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7) = '1', "151", "damaged RSTDAA not executed");
    for k in 0 to 7 loop
      by := x"FC" xor sl(2**k, 8);
      irq_clr;
      start;
      hdr(to_integer(unsigned(by(7 downto 1))), by(0));
      sb_v.chk(ack = '0', "150", "header one bit off refused");
      irq_expect(8, "150", "TE0 flag");
      stop;
      s7e;
      sb_v.chk(ack = '0', "150", "silent after TE0");
      exit_pat;
      s7e;
      sb_v.chk(ack = '1', "150", "HDR Exit Pattern recovers TE0");
      stop;
    end loop;
    irq_clr;
    s7e;
    wbyte(x"06", '1');
    stop;
    wait for 55 us;
    s7e;
    sb_v.chk(ack = '0', "157", "55 us are not enough");
    stop;
    wait for 62 us;
    s7e;
    sb_v.chk((ack = '1') = FULL, "157", "60 us of quiet bus");
    stop;
    if not FULL then
      s7e;
      exit_pat;
    end if;
    ccc(16#20#);
    sr;
    hdr(16#2A#, W);
    sb_v.chk(ack = '0', "158", "silent in HDR mode");
    stop;
    wait for 62 us;
    s7e;
    sb_v.chk(ack = '0', "158", "quiet time does not end HDR mode");
    exit_pat;
    s7e;
    sb_v.chk(ack = '1', "158", "HDR Exit Pattern ends HDR mode");
    stop;
    -- Three falling edges are not an exit pattern
    ccc(16#27#);
    wait for 5 ns;
    m_sda <= '1';
    wait for 40 ns;
    for i in 1 to 3 loop
      m_sda <= '0';
      wait for 40 ns;
      m_sda <= '1';
      wait for 40 ns;
    end loop;
    sr;
    hdr(16#7E#, W);
    sb_v.chk(ack = '0', "158", "three edges do not end HDR mode");
    exit_pat;

    ------------------------------------------------------------------------
    sb_v.tc("TC_T50_target_reset");
    to_da(16#2A#);
    np := n_periph;
    nc := n_chip;
    s7e;
    trst_pat;
    sb_v.chk(n_periph = np + 1 and n_chip = nc, "159", "first pattern: peripheral reset");
    hrd(R_STAT);
    sb_v.chk(d(7) = '1', "159", "address kept by peripheral reset");
    s7e;
    trst_pat;
    sb_v.chk(n_chip = nc + 1, "159", "second pattern: whole target");
    hrd(R_STAT);
    sb_v.chk(d(7) = '0', "159", "address cleared by whole-target reset");
    irq_expect(15, "159", "RST_PERIPH flag");
    irq_expect(16, "159", "RST_CHIP flag");
    to_da(16#2A#);
    np := n_periph;
    nc := n_chip;
    s7e;
    trst_pat;
    dget(16#90#, 16#2A#);
    s7e;
    trst_pat;
    sb_v.chk(n_periph = np + 2 and n_chip = nc, "159", "GETSTATUS stops the escalation");
    dget(16#90#, 16#2A#);
    np := n_periph;
    ccc(16#2A#);
    wbyte(x"00");
    trst_pat;
    sb_v.chk(n_periph = np and n_chip = nc, "138", "RSTACT 00: no reset");
    ccc(16#2A#);
    wbyte(x"01");
    wbyte(x"02");
    trst_pat;
    sb_v.chk(n_periph = np + 1, "138", "RSTACT 01: peripheral reset");
    np := n_periph;
    ccc(16#2A#);
    wbyte(x"02");
    stop;
    s7e;
    trst_pat;
    sb_v.chk(n_chip = nc and n_periph = np + 1, "138", "RSTACT forgotten at the next START");
    dget(16#90#, 16#2A#);
    np := n_periph;
    s7e;
    trst_pat(12);
    sb_v.chk(n_periph = np, "159", "12 edges are no reset pattern");
    s7e;
    trst_pat(14, true);
    sb_v.chk(n_periph = np, "159", "SCL pulse breaks the pattern");
    ccc(16#9A#);
    wbyte(x"81");
    sr;
    hdr(16#2A#, R);
    rbyte;
    sb_v.chk(ack = '1' and by = x"01" and t = '0', "138", "peripheral reset time");
    stop;
    ccc(16#9A#);
    wbyte(x"82");
    sr;
    hdr(16#2A#, R);
    rbyte;
    sb_v.chk(ack = '1' and by = x"01" and t = '0', "138", "whole-target reset time");
    stop;
    ccc(16#2A#);
    wbyte(x"05");
    trst_pat;
    sb_v.chk(n_periph = np + 1, "138", "unknown RSTACT byte: default action");
    ccc(16#9A#);
    wbyte(x"02");
    sr;
    hdr(16#2A#, W);
    sb_v.chk(ack = '1', "138", "direct RSTACT acknowledged");
    trst_pat;
    sb_v.chk(n_chip = nc + 1, "138", "direct RSTACT 02: whole target");

    ------------------------------------------------------------------------
    sb_v.tc("TC_T60_ibi");
    b_en <= '1';
    to_da(16#2A#);
    dset1(16#87#, SB, 16#10#*2);
    hwr(R_IBI, x"000004A6");
    hwr(R_PAY, x"44332211");
    hwr(R_IEN, x"00000004");
    irq_clr;
    s7e;
    stop;
    t0 := now;
    hwr(R_CTRL, x"00000003");
    if to_x01(sda) = '1' then
      wait until to_x01(sda) = '0' for 5 us;
    end if;
    sb_v.chk(now - t0 >= 700 ns and now - t0 < 1200 ns, "140",
      "START request after 1 us of free bus");
    serve(0 ns, '1');
    sb_v.chk(by = sl(16#2A#, 7) & '1', "140", "address and R");
    if FULL then
      rbyte;
      sb_v.chk(by = x"A6" and t = '1', "142", "mandatory byte");
      for i in 1 to 4 loop
        rbyte;
        sb_v.chk(by = sl(i*17, 8), "142", "payload byte");
      end loop;
      sb_v.chk(t = '0', "142", "T=0 after the payload");
    else
      sb_v.chk(ack = '1', "142", "no payload without BCR bit 2");
    end if;
    stop;
    irq_expect(2, "142", "IBI_DONE flag");
    sb_v.chk(irq = '1', "304", "interrupt output");
    hrd(R_STAT);
    sb_v.chk(d(16) = '1', "142", "request accepted");
    hrd(R_CTRL);
    sb_v.chk(d = x"00000001", "142", "request cleared");
    irq_clr;
    wait for 10 * T_CLK;
    sb_v.chk(irq = '0', "304", "interrupt output cleared");
    -- Refused
    hwr(R_CTRL, x"00000003");
    serve(5 us, '0');
    stop;
    hrd(R_STAT);
    sb_v.chk(d(16) = '0', "143", "refusal reported");
    irq_expect(2, "143", "IBI_DONE flag after refusal");
    irq_clr;
    if FULL then
      -- Payload limit from SETMRL, abort by the controller
      ccc(16#0A#);
      wbyte(x"01");
      wbyte(x"00");
      wbyte(x"03");
      hwr(R_CTRL, x"00000003");
      stop;
      serve(5 us, '1');
      rbyte;
      rbyte;
      sb_v.chk(t = '1', "142", "below the IBI limit");
      rbyte;
      sb_v.chk(t = '0', "142", "SETMRL limits the payload");
      stop;
      irq_clr;
      hwr(R_CTRL, x"00000003");
      serve(5 us, '1');
      rbyte(true);
      stop;
      irq_expect(2, "142", "done after abort");
      hrd(R_STAT);
      sb_v.chk(d(16) = '1', "142", "abort counts as accepted");
      irq_clr;
      -- Stalled payload
      hwr(R_CTRL, x"00000003");
      serve(5 us, '1');
      rx_bit(half, half);
      wait for 105 us;
      sb_v.chk(a_oe = '0', "160", "payload released after stall");
      stop;
      irq_expect(6, "160", "STALL flag in IBI");
      irq_clr;
    end if;
    -- Arbitration in a START made by the controller
    sb_v.tc("TC_T61_ibi_arbitration");
    s7e;
    hwr(R_CTRL, x"00000003");
    stop;
    start;
    for i in 7 downto 0 loop
      wait for 5 ns;
      if i = 0 then
        m_sda <= '0';
      else
        m_sda <= 'Z';
      end if;
      wait for od - 5 ns;
      by(i) := to_x01(sda);
      m_scl <= '1';
      wait for hi;
      m_scl <= '0';
    end loop;
    sb_v.chk(by(7 downto 1) = sl(16#2A#, 7), "141", "request wins over 7E");
    ack_hand;
    sb_v.chk(ack = '1', "141", "own address with W: target yields and acknowledges");
    stop;
    rx_end('0', "141", "message after lost arbitration");
    serve(5 us, '1');
    sb_v.chk(by = sl(16#2A#, 7) & '1', "141", "request repeated");
    if FULL then
      rbyte(true);
    end if;
    stop;
    b_ibi <= '1';
    hwr(R_CTRL, x"00000003");
    serve(5 us, '1');
    sb_v.chk(by = sl(16#10#, 7) & '1', "141", "lower address wins");
    rbyte;
    stop;
    b_ibi <= '0';
    serve(5 us, '1');
    sb_v.chk(by = sl(16#2A#, 7) & '1', "141", "loser repeats");
    if FULL then
      rbyte(true);
    end if;
    stop;
    irq_clr;
    ccc(16#01#);
    wbyte(x"01");
    stop;
    hwr(R_CTRL, x"00000003");
    serve(5 us, '1');
    sb_v.chk(ack = '0', "144", "no request while disabled");
    start;
    hdr(16#7E#, W);
    sb_v.chk(ack = '1', "144", "no arbitration while disabled");
    wbyte(x"00");
    wbyte(x"01");
    stop;
    serve(5 us, '1');
    sb_v.chk(ack = '1', "144", "request after ENEC");
    if FULL then
      rbyte(true);
    end if;
    stop;

    wait for 2 us;
    wait until rising_edge(clk);
    b_ibi <= '1';
    wait until rising_edge(clk);
    b_ibi <= '0';
    serve(1 us, '0');
    sb_v.chk(by = x"FF", "140", "withdrawn request leaves a clean START");
    stop;
    s7e;
    sb_v.chk(ack = '1', "140", "bus usable after a withdrawn request");
    stop;

    ------------------------------------------------------------------------
    sb_v.tc("TC_T70_hot_join");
    b_en <= '0';
    restart_dut;
    irq_clr;
    t0 := now;
    hwr(R_CTRL, x"00000005");
    slow;
    serve(300 us, '0');
    if FULL then
      sb_v.chk(by = x"04", "145", "address 02 and W");
      sb_v.chk(now - t0 > 195 us, "145", "waits for the idle bus");
      stop;
      hrd(R_STAT);
      sb_v.chk(d(16) = '0', "145", "refusal reported");
      irq_expect(3, "145", "HJ_DONE flag");
      hrd(R_CTRL);
      sb_v.chk(d(2) = '0', "145", "request cleared");
      s7e;
      wbyte(x"01");
      wbyte(x"08");
      stop;
      hwr(R_CTRL, x"00000005");
      serve(300 us, '1');
      sb_v.chk(ack = '0', "146", "no Hot-Join while disabled");
      ccc(16#00#);
      wbyte(x"08");
      stop;
      start;
      for i in 7 downto 0 loop
        rx_bit(od, hi);
        by(i) := b;
      end loop;
      tx_od('0');
      sb_v.chk(by = x"04", "145", "joins at a START of the controller");
      stop;
      hrd(R_STAT);
      sb_v.chk(d(16) = '1', "145", "acceptance reported");
    else
      sb_v.chk(ack = '0', "145", "Hot-Join removed by generic");
    end if;

    ------------------------------------------------------------------------
    sb_v.tc("TC_T71_corner_cases");
    restart_dut;
    open_i3c;
    ccc(16#8E#);
    sr;
    hdr(SA, R);
    sb_v.chk(ack = '0', "113", "GET to the static address refused");
    stop;
    hwr(R_CTRL, x"00000003");
    wait for 5 us;
    sb_v.chk(a_oe = '0' and to_x01(sda) = '1', "140", "no request without a dynamic address");
    hwr(R_CTRL, x"00000001");
    for k in 1 to 2 loop
      dset1(16#87#, SA, k*2);
      hrd(R_STAT);
      sb_v.chk(d(7) = '0', "126", "SETDASA with address 0" & integer'image(k) & " ignored");
    end loop;
    ccc(16#87#);
    sr;
    hdr(SA, W);
    wbyte(sl(16#2A#*2, 8));
    wbyte(sl(16#2B#*2, 8));
    stop;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"AA", "122", "surplus SETDASA byte ignored");
    ccc(16#94#);
    wbyte(x"00");
    sr;
    hdr(16#2A#, R);
    sb_v.chk(ack = '0', "139", "GETMXDS with a defining byte refused");
    stop;
    -- SCL falls first on an idle bus: neither a START nor idle any longer
    hwr(R_CTRL, x"00000005");
    wait for 250 us;
    sb_v.chk(a_oe = '0' and to_x01(sda) = '1', "145", "no Hot-Join with a dynamic address");
    m_scl <= '0';
    wait for 1 us;
    m_scl <= '1';
    wait for 1 us;
    s7e;
    sb_v.chk(ack = '1', "008", "bus usable after a lone SCL pulse");
    stop;
    hwr(R_CTRL, x"00000001");
    -- Request while the controller is asleep: the 100 us limit does not apply
    hwr(R_IBI, x"000004A6");
    hwr(R_PAY, x"44332211");
    irq_clr;
    wait for 120 us;                         -- the stall timer has expired on the idle bus
    hwr(R_CTRL, x"00000003");
    wait until to_x01(sda) = '0' for 5 us;
    wait for 150 us;
    sb_v.chk(a_oe = '1' and to_x01(sda) = '0', "160", "START request stays");
    m_scl <= '0';
    wait for 150 us;
    sb_v.chk(a_oe = '1' and to_x01(sda) = '0', "160", "request header stays");
    for i in 7 downto 0 loop
      rx_bit(od, hi);
      by(i) := b;
    end loop;
    tx_od('0');
    sb_v.chk(by = sl(16#2A#, 7) & '1', "160", "header complete after the pause");
    if FULL then
      rbyte(true);
    end if;
    stop;
    hrd(R_IRQ);
    sb_v.chk(d(6) = '0' and d(2) = '1', "160", "request done, no STALL flag");
    if FULL then
      -- The payload follows a GET CCC directly
      irq_clr;
      dget(16#8E#, 16#2A#);
      hwr(R_CTRL, x"00000003");
      serve(5 us, '1');
      n := 0;
      loop
        rbyte;
        n := n + 1;
        exit when t = '0' or n = 20;
      end loop;
      stop;
      sb_v.chk(n = 5 and by = x"44", "142", "full payload after a GET CCC");
      ccc(16#0A#);
      wbyte(x"01");
      wbyte(x"00");
      wbyte(x"00");
      stop;
      hwr(R_IBI, x"000006A6");
      hwr(R_CTRL, x"00000003");
      serve(5 us, '1');
      n := 0;
      loop
        rbyte;
        n := n + 1;
        exit when t = '0' or n = 20;
      end loop;
      stop;
      sb_v.chk(n = 5 and by = x"44", "142", "IBI limit 0 and a length above the generic");
    end if;
    -- Error counter at its end
    irq_clr;
    hrd(R_ERR);
    n := to_integer(unsigned(d(15 downto 0)));
    force_err(true);
    ccc(16#8D#);
    sr;
    hdr(16#2A#, W);
    stop;
    irq_expect(13, "404", "error while the counter is full");
    hrd(R_ERR);
    sb_v.chk(d(15 downto 0) = x"FFFF", "404", "full counter read");
    force_err(false);
    hrd(R_ERR);
    sb_v.chk(unsigned(d(15 downto 0)) = n, "404", "full counter does not wrap");

    ------------------------------------------------------------------------
    sb_v.tc("TC_T80_state_upset");
    to_da(16#2A#);
    for k in 0 to 63 loop
      code6 := sl(k, 6);
      if (xor code6) = '0' or unsigned(code6(5 downto 1)) > 15 then
        irq_clr;
        force_state(code6);
        wait for 10*T_CLK;
        hrd(R_IRQ);
        e := d(7);
        s7e;
        sb_v.chk(e = '1' and ack = '1' and a_oe = '0', "400", "illegal state " & hx("00" & code6) &
          " recovered");
        stop;
      end if;
    end loop;
    hrd(R_STAT);
    sb_v.chk(d(7 downto 0) = x"AA", "400", "address survives");
    sb_v.tc("TC_T81_reset_during_transfer");
    tx(0);
    tx(0);
    s7e;
    sr;
    hdr(16#2A#, R);
    rx_bit(half, half);
    wait for 30 ns;
    sb_v.chk(a_oe = '1', "002", "driving before reset");
    wait until falling_edge(clk);
    rst_n <= '0';
    wait for 1 ns;
    sb_v.chk(a_oe = '0', "002", "SDA released without a clock edge");
    to_da(16#2A#);
    tx(0);
    tx(0);
    s7e;
    sr;
    hdr(16#2A#, R);
    rx_bit(half, half);
    hwr(R_CTRL, x"00000000");
    wait for 4*T_CLK;
    sb_v.chk(a_oe = '0', "309", "SDA released by disable");
    stop;

    sb_v.summary("tb_target");
    stop_sim <= true;
    wait;
  end process p_test;
end architecture sim;
