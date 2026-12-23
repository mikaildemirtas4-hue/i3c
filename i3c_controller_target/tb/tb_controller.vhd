--------------------------------------------------------------------------------
-- Project      : I3C Controller and Target
-- File         : tb_controller.vhd
-- Author       : Mikail Demirtaş
-- Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
-- License      : Evaluation license, see LICENSE.md
-- Created      : 2026-12-22
-- Standard     : VHDL-2008, simulation only
-- Description  : Requirement-based tests of the controller. Two I3C targets
--                answer on the bus. A passive monitor in this file decodes
--                the bus independently of the RTL.
--------------------------------------------------------------------------------
-- Version  Date        Author               Change
-- 1.0.0    2026-12-22  Mikail Demirtaş      First release
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tb_pkg.all;

entity tb_controller is
  generic (
    G_APB     : boolean  := false;
    G_CLK_KHZ : positive := 200000;
    G_SYNC    : positive := 2
  );
end entity tb_controller;

architecture sim of tb_controller is
  constant T_CLK : time := 1 ms / G_CLK_KHZ;
  shared variable sb_v : score_t;
  signal clk, rst_n : std_logic := '0';
  signal stop_sim   : boolean := false;
  signal scl, sda   : std_logic;
  signal c_scl, c_scloe, c_sda, c_sdaoe, irq : std_logic;
  signal inj        : std_logic := '0';
  signal xcheck     : boolean := true;
  signal nx         : natural := 0;
  signal req : host_req_t := HOST_IDLE;
  signal rsp : host_rsp_t;
  signal awaddr, araddr, paddr : byte_t;
  signal awvalid, awready, wvalid, wready, bvalid, bready : std_logic := '0';
  signal arvalid, arready, rvalid, rready, psel, penable, pwrite, pready,
    pslverr : std_logic := '0';
  signal wdata, rdata, pwdata, prdata : std_logic_vector(31 downto 0) := (others => '0');
  signal wstrb : std_logic_vector(3 downto 0);
  signal bresp, rresp : std_logic_vector(1 downto 0) := "00";

  type sl2 is array (0 to 1) of std_logic;
  type by2 is array (0 to 1) of byte_t;
  type da2 is array (0 to 1) of std_logic_vector(6 downto 0);
  type nat2 is array (0 to 1) of natural;
  type mem2 is array (0 to 1) of bytes_t(0 to 255);
  signal t_en, t_rdy, t_ibi, t_hj : sl2 := "00";
  signal t_txv                    : sl2 := "11";
  signal t_txn                    : nat2 := (1000, 1000);   -- bytes offered before "last"
  signal t_dav, t_ack, t_ibid, t_hjd, t_rper, t_rchip : sl2;
  signal t_da    : da2;
  signal rx_n    : nat2 := (0, 0);
  signal rx_m    : mem2;
  signal per_n, chip_n, ibi_ok_n, ibi_ko_n : nat2 := (0, 0);
  signal t_len   : byte_t := x"02";

  -- Wire log: 0..511 = byte & ninth bit, -1 START, -2 repeated START, -3 STOP
  type log_t is array (0 to 255) of integer;
  signal wlog    : log_t := (others => -9);
  signal wn      : natural := 0;
  signal wclr    : boolean := false;
  signal falls   : natural := 0;
  signal t_low_min, t_high_min : time := 1 sec;
  signal t_high_first : time := 0 ns;

  constant R_CTRL : natural := 16#08#;
  constant R_STAT : natural := 16#0C#;
  constant R_IRQ  : natural := 16#10#;
  constant R_IEN  : natural := 16#14#;
  constant R_TOD  : natural := 16#18#;
  constant R_TPP  : natural := 16#1C#;
  constant R_TI2  : natural := 16#20#;
  constant R_TBUS : natural := 16#24#;
  constant R_ARG  : natural := 16#28#;
  constant R_CMD  : natural := 16#2C#;
  constant R_RSP  : natural := 16#30#;
  constant R_TX   : natural := 16#34#;
  constant R_RX   : natural := 16#38#;
  constant R_IBI  : natural := 16#3C#;
  constant R_DAA  : natural := 16#40#;
  constant R_ID0  : natural := 16#44#;
  constant R_ID1  : natural := 16#48#;
  constant R_ID2  : natural := 16#4C#;
  constant R_IMAX : natural := 16#50#;
  constant R_ACC  : natural := 16#60#;
  constant R_PAY  : natural := 16#70#;
  -- CMD register flags
  constant F_R    : natural := 128;
  constant F_DAA  : natural := 256;
  constant F_EXIT : natural := 512;
  constant F_TRST : natural := 768;
  constant F_I2C  : natural := 1024;
  constant F_7E   : natural := 2048;
  constant F_STOP : natural := 4096;
  constant F_CCC  : natural := 8192;
  constant F_DB   : natural := 16384;
begin
  clk <= not clk after T_CLK/2 when not stop_sim;
  scl <= c_scl when c_scloe = '1' else 'Z';
  scl <= 'H';
  sda <= c_sda when c_sdaoe = '1' else 'Z';
  sda <= '0' when inj = '1' else 'Z';
  sda <= 'H';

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
    dut : entity work.i3c_controller_apb
      generic map (
        G_CLK_KHZ     => G_CLK_KHZ,
        G_SYNC_STAGES => G_SYNC,
        G_FIFO_LOG2   => 4
      )
      port map (
        clk_i   => clk,
        rst_n_i => rst_n,
        paddr   => paddr,
        psel    => psel,
        penable => penable,
        pwrite  => pwrite,
        pwdata  => pwdata,
        pready  => pready,
        prdata  => prdata,
        pslverr => pslverr,
        irq_o   => irq,
        scl_i   => scl,
        scl_o   => c_scl,
        scl_oe  => c_scloe,
        sda_i   => sda,
        sda_o   => c_sda,
        sda_oe  => c_sdaoe
      );
  else generate
    dut : entity work.i3c_controller_axil
      generic map (
        G_CLK_KHZ     => G_CLK_KHZ,
        G_SYNC_STAGES => G_SYNC,
        G_FIFO_LOG2   => 4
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
        scl_i         => scl,
        scl_o         => c_scl,
        scl_oe        => c_scloe,
        sda_i         => sda,
        sda_o         => c_sda,
        sda_oe        => c_sdaoe
      );
  end generate;

  g_t : for i in 0 to 1 generate
    signal o, oe, v, r : std_logic;
    signal rd, tx : byte_t := sl(16#40# + 64*i, 8);
    signal last : std_logic;
    signal cnt : natural := 0;
  begin
    sda  <= o when oe = '1' else 'Z';
    last <= '1' when cnt + 1 >= t_txn(i) else '0';
    u_t : entity work.i3c_target_core
      generic map (
        G_CLK_KHZ     => G_CLK_KHZ,
        G_STATIC_ADDR => sl(16#50# + i, 7),
        G_PID         => x"04A100005" & sl(i + 1, 12),
        G_BCR         => x"06",
        G_DCR         => sl(16#C0# + i, 8)
      )
      port map (
        clk_i         => clk,
        rst_n_i       => rst_n,
        enable_i      => t_en(i),
        scl_i         => scl,
        sda_i         => sda,
        sda_o         => o,
        sda_oe        => oe,
        rx_data_o     => rd,
        rx_valid_o    => v,
        rx_ready_i    => t_rdy(i),
        rx_end_o      => open,
        rx_err_o      => open,
        tx_data_i     => tx,
        tx_last_i     => last,
        tx_valid_i    => t_txv(i),
        tx_ready_o    => r,
        tx_end_o      => open,
        ibi_req_i     => t_ibi(i),
        ibi_mdb_i     => sl(16#A0# + i, 8),
        ibi_len_i     => t_len,
        ibi_payload_i => x"D4D3D2D1",
        ibi_done_o    => t_ibid(i),
        hj_req_i      => t_hj(i),
        hj_done_o     => t_hjd(i),
        req_ack_o     => t_ack(i),
        pend_int_i    => x"9",
        status_msb_i  => x"E1",
        da_o          => t_da(i),
        da_vld_o      => t_dav(i),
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
        rst_periph_o  => t_rper(i),
        rst_chip_o    => t_rchip(i)
      );
    process (clk) begin
      if rising_edge(clk) then
        if v = '1' then
          rx_m(i)(rx_n(i) mod 256) <= rd;
          rx_n(i) <= rx_n(i) + 1;
        end if;
        if r = '1' then
          tx <= std_logic_vector(unsigned(tx) + 1);
          cnt <= cnt + 1;
        end if;
        if t_txn(i) = 1000 then
          cnt <= 0;
        end if;
        if t_rper(i) = '1' then
          per_n(i) <= per_n(i) + 1;
        end if;
        if t_rchip(i) = '1' then
          chip_n(i) <= chip_n(i) + 1;
        end if;
        if (t_ibid(i) = '1' or t_hjd(i) = '1') and t_ack(i) = '1' then
          ibi_ok_n(i) <= ibi_ok_n(i) + 1;
        end if;
        if (t_ibid(i) = '1' or t_hjd(i) = '1') and t_ack(i) = '0' then
          ibi_ko_n(i) <= ibi_ko_n(i) + 1;
        end if;
      end if;
    end process;
  end generate;

  p_x : process
  begin
    wait until sda = 'X';
    wait for 5*T_CLK + 1 ns;
    if sda = 'X' and xcheck then
      nx <= nx + 1;
      sb_v.chk(false, "201", "SDA contention");
    end if;
  end process p_x;

  -- Passive wire monitor
  p_mon : process
    variable nb, nw : natural := 0;
    variable w  : unsigned(8 downto 0);
    variable tr, tf : time := 0 ns;
    procedure put(v : integer) is
    begin
      wlog(nw mod 256) <= v;
      nw := nw + 1;
      wn <= nw;
    end procedure;
  begin
    wait on scl, sda, wclr;
    if wclr'event then
      nw := 0;
      wn <= 0;
      falls <= 0;
      t_low_min <= 1 sec;
      t_high_min <= 1 sec;
      t_high_first <= 0 ns;
      wlog <= (others => -9);
    elsif scl'event and to_x01(scl) = '1' and to_x01(scl'last_value) = '0' then
      if now - tf < t_low_min then
        t_low_min <= now - tf;
      end if;
      tr := now;
      w := w(7 downto 0) & to_x01(sda);
      nb := nb + 1;
    elsif scl'event and to_x01(scl) = '0' then
      if nb > 0 then
        if now - tr < t_high_min then
          t_high_min <= now - tr;
        end if;
        if t_high_first = 0 ns then
          t_high_first <= now - tr;
        end if;
      end if;
      tf := now;
      falls <= falls + 1;
      if nb = 9 then
        put(to_integer(w));
        nb := 0;
      end if;
    elsif sda'event and to_x01(scl) = '1' and scl'last_event > 0 ns then
      if to_x01(sda) = '0' and to_x01(sda'last_value) = '1' then
        -- repeated START inside a T bit
        if nb = 9 then
          put(to_integer(w));
        end if;
        if nb = 0 then
          put(-1);
        else
          put(-2);
        end if;
        nb := 0;
      elsif to_x01(sda) = '1' and to_x01(sda'last_value) = '0' then
        put(-3);
        nb := 0;
      end if;
    end if;
  end process p_mon;

  p_test : process
    variable d : std_logic_vector(31 downto 0);
    variable e : std_logic;
    variable n0, n1, k0 : natural;
    variable t0 : time;
    type ints is array (natural range <>) of integer;
    constant S : integer := -1;
    constant SR : integer := -2;
    constant P : integer := -3;
    constant H7E : integer := 16#FC#*2;            -- 7E/W acknowledged

    procedure hwr(a : natural; v : std_logic_vector(31 downto 0);
      st : std_logic_vector(3 downto 0) := "1111") is
    begin
      wait until rising_edge(clk);
      req <= (sl(a, 8), v, st, '1', '0');
      wait until rising_edge(clk);
      req.wr <= '0';
      wait until rising_edge(clk) and rsp.done = '1';
      e := rsp.err;
    end procedure;
    procedure hwn(a : natural; v : natural) is
    begin
      hwr(a, std_logic_vector(to_unsigned(v, 32)));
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
    -- odd parity ninth bit of a written byte
    function wp(v : natural) return integer is
      variable b : byte_t := sl(v, 8);
    begin
      if (xor b) = '1' then
        return 2*v;
      else
        return 2*v + 1;
      end if;
    end function;
    -- addr W, ACK
    function a_w(a : natural) return integer is
    begin
      return a*4;
    end function;
    -- addr R, ACK
    function a_r(a : natural) return integer is
    begin
      return a*4 + 2;
    end function;
    procedure clr is
    begin
      wclr <= not wclr;
      wait for 1 ns;
    end procedure;
    procedure wire(x : ints; r : string; what : string) is
      variable ok : boolean := wn = x'length;
      variable l  : string(1 to 1);
    begin
      for i in x'range loop
        if wlog(i - x'low) /= x(i) then
          ok := false;
        end if;
      end loop;
      sb_v.chk(ok, r, "wire: " & what);
      if not ok then
        for i in 0 to wn - 1 loop
          report integer'image(wlog(i));
        end loop;
      end if;
    end procedure;
    procedure cmd(a : natural; f : natural; len : natural := 0; code : natural := 0;
      db : natural := 0) is
    begin
      hwr(R_ARG, sl(len, 16) & sl(db, 8) & sl(code, 8));
      hwn(R_CMD, a + f);
    end procedure;
    procedure resp(st : natural; len : natural; r : string; what : string) is
    begin
      for i in 0 to 20000 loop
        hrd(R_RSP);
        exit when d(31) = '0';
      end loop;
      sb_v.chk(d = x"000" & sl(st, 4) & sl(len, 16), r, what & ": status and length");
    end procedure;
    procedure idle_rsp is                    -- take a response of any kind
    begin
      for i in 0 to 20000 loop
        hrd(R_RSP);
        exit when d(31) = '0';
      end loop;
    end procedure;
    procedure rx(v : natural; r : string; what : string) is
    begin
      hrd(R_RX);
      sb_v.chk(d = x"000000" & sl(v, 8), r, what);
    end procedure;
    procedure ibi(v : natural; r : string; what : string) is      -- last & header & byte
    begin
      for i in 0 to 2000 loop
        hrd(R_IBI);
        exit when d(31) = '0';
      end loop;
      sb_v.chk(d = x"00000" & "00" & sl(v, 10), r, what);
    end procedure;
    procedure idle is
    begin
      for i in 0 to 20000 loop
        hrd(R_STAT);
        exit when d(0) = '0';
      end loop;
    end procedure;
    procedure reset(ctrl : natural := 1) is
    begin
      rst_n <= '0';
      wait for 100 ns;
      wait until falling_edge(clk);
      rst_n <= '1';
      wait for 100 ns;
      hwn(R_CTRL, ctrl);
      wait for 2 us;
      clr;
    end procedure;
    -- Pull SDA low for one bit: after SCL fall number n, counted from clr
    procedure inject(n : natural) is
    begin
      wait until falls = n;
      wait for 2 ns;
      inj <= '1';
      wait until falls = n + 1;
      wait for 1 ns;
      inj <= '0';
    end procedure;
    procedure daa2 is
    begin
      hwn(R_DAA, 16#0208#);
      cmd(0, F_DAA);
      resp(7, 2, "213", "ENTDAA with exactly enough addresses");
      for i in 0 to 1 loop
        hrd(R_ID2);
      end loop;
      clr;
    end procedure;
    procedure pulse_ibi(i : natural) is
    begin
      t_ibi(i) <= '1';
      wait until t_ibid(i) = '1' for 1 ms;
      t_ibi(i) <= '0';
    end procedure;
    procedure upset(bitfsm : boolean; code : std_logic_vector(5 downto 0)) is
      alias bit_state_q is
        <<signal .tb_controller.g_dut.dut.u_regs.u_core.u_bit.state_q :
          std_logic_vector(3 downto 0)>>;
      alias cmd_state_q is
        <<signal .tb_controller.g_dut.dut.u_regs.u_core.state_q :
          std_logic_vector(5 downto 0)>>;
    begin
      if bitfsm then
        bit_state_q <= force code(3 downto 0);
        wait until rising_edge(clk);
        bit_state_q <= release;
      else
        cmd_state_q <= force code;
        wait until rising_edge(clk);
        cmd_state_q <= release;
      end if;
    end procedure;
    -- Known state for all devices: queues empty, addresses 08 and 09 assigned
    procedure recover is
    begin
      hwn(R_CTRL, 16#78#);
      wait for 1 us;
      hwn(R_CTRL, 7);
      for i in 0 to 15 loop
        hrd(R_ID2);                          -- read the assignment results away
      end loop;
      cmd(0, F_EXIT);
      idle_rsp;
      cmd(0, F_CCC + F_STOP, 0, 6);
      idle_rsp;
      hwn(R_DAA, 16#0208#);
      cmd(0, F_DAA);
      idle_rsp;
      hwn(R_CTRL, 16#7F#);
    end procedure;
    -- Take the enable away exactly in the given state of the command or bit state machine
    procedure disable_in(name : string; code : std_logic_vector(5 downto 0);
      bitfsm : boolean := false) is
      alias en_q is <<signal .tb_controller.g_dut.dut.u_regs.en_q : std_logic>>;
      alias bit_state_q is
        <<signal .tb_controller.g_dut.dut.u_regs.u_core.u_bit.state_q :
          std_logic_vector(3 downto 0)>>;
      alias cmd_state_q is
        <<signal .tb_controller.g_dut.dut.u_regs.u_core.state_q :
          std_logic_vector(5 downto 0)>>;
      variable hit : boolean;
    begin
      if bitfsm then
        if bit_state_q /= code(3 downto 0) then
          wait until bit_state_q = code(3 downto 0) for 400 us;
        end if;
        hit := bit_state_q = code(3 downto 0);
      else
        if cmd_state_q /= code then
          wait until cmd_state_q = code for 400 us;
        end if;
        hit := cmd_state_q = code;
      end if;
      en_q <= force '0';
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      wait for 1 ns;
      sb_v.chk(hit and c_sdaoe = '0' and c_scloe = '0' and bit_state_q = "0001"
        and cmd_state_q = "000001", "309", "disabled in state " & name);
      en_q <= release;
      t_ibi <= "00";
      recover;
    end procedure;
    function cyc(ns : natural) return time is        -- programmed time, rounded up
      variable n : natural := (ns * (G_CLK_KHZ/1000) + 999) / 1000;
    begin
      if n < 4 then
        n := 4;
      end if;
      return n * T_CLK;
    end function;
    variable c6 : std_logic_vector(5 downto 0);
  begin
    ------------------------------------------------------------------------
    sb_v.tc("TC_C01_reset_and_registers");
    wait for 20 ns;
    sb_v.chk(c_scloe = '0' and c_sdaoe = '0' and irq = '0', "002", "outputs passive in reset");
    rst_n <= '1';
    wait for 100 ns;
    hrd(0);
    sb_v.chk(d = x"49334343" and e = '0', "308", "ID");
    hrd(4);
    sb_v.chk(d = x"00010000", "308", "VERSION");
    sb_v.chk(c_scloe = '0', "309", "pads passive while disabled");
    for i in 0 to 31 loop
      if i <= 1 or i = 3 or i = 12 or i = 14 or i = 15 or (i >= 17 and i <= 19)
        or (i >= 21 and i <= 23) then
        hwr(4*i, x"FFFFFFFF");
        sb_v.chk(e = '1', "302", "write refused");
      end if;
    end loop;
    hrd(16#80#);
    sb_v.chk(e = '1', "302", "unmapped read refused");
    hrd(16#54#);
    sb_v.chk(e = '1', "302", "unmapped read refused");
    for i in 6 to 9 loop
      hwr(4*i, x"0ABC0543");
      hrd(4*i);
      sb_v.chk(d = x"0ABC0543", "200", "timing register read back");
      hwr(4*i, x"05430ABC");
      hrd(4*i);
      sb_v.chk(d = x"05430ABC", "200", "timing register read back");
    end loop;
    for i in 24 to 31 loop
      hwr(4*i, std_logic_vector(to_unsigned(i*16#1234567#, 32)));
    end loop;
    for i in 24 to 31 loop
      hrd(4*i);
      sb_v.chk(d = std_logic_vector(to_unsigned(i*16#1234567#, 32)), "300", "IBI table read back");
      hwr(4*i, x"00000000");
    end loop;
    hwn(R_IMAX, 16#A5#);
    hrd(R_IMAX);
    sb_v.chk(d = x"000000A5", "300", "IBI_MAX read back");
    hwn(R_DAA, 16#7F55#);
    hrd(R_DAA);
    sb_v.chk(d = x"00007F55", "300", "DAA_CFG read back");
    hwr(R_ARG, x"DEADBEEF");
    hrd(R_ARG);
    sb_v.chk(d = x"DEADBEEF", "300", "CMD_ARG read back");
    hwr(R_IEN, x"FFFFFFFF");
    hrd(R_IEN);
    sb_v.chk(d = x"0000007F", "304", "IRQ_ENABLE read back");
    hwn(R_IEN, 0);
    if not G_APB then
      hwr(R_ARG, x"00000000", "1110");
      sb_v.chk(e = '1', "303", "partial write refused");
      hrd(R_ARG);
      sb_v.chk(d = x"DEADBEEF", "303", "partial write has no effect");
    else
      sb_v.chk(true, "301", "register access over APB");
    end if;
    hrd(R_RX);
    sb_v.chk(d = x"80000000", "306", "empty RXDATA");
    hrd(R_RSP);
    sb_v.chk(d = x"80000000", "306", "empty RSP");
    hrd(R_IBI);
    sb_v.chk(d = x"80000000", "306", "empty IBI");
    hrd(R_ID2);
    sb_v.chk(d = x"80000000", "306", "empty DAA result");
    hrd(R_ID0);
    sb_v.chk(d = x"00000000", "306", "empty DAA PID");
    hrd(R_ID1);
    sb_v.chk(d = x"00000000", "306", "empty DAA PID high");
    for i in 0 to 15 loop
      hwn(R_TX, i);
      sb_v.chk(e = '0', "305", "TX byte accepted");
    end loop;
    hwn(R_TX, 1);
    sb_v.chk(e = '1', "305", "write to full TX FIFO refused");
    for i in 0 to 7 loop
      cmd(9, F_STOP, 1);
      sb_v.chk(e = '0', "305", "command accepted");
    end loop;
    cmd(9, F_STOP, 1);
    sb_v.chk(e = '1', "305", "write to full command FIFO refused");
    hrd(R_STAT);
    sb_v.chk(d(4) = '1' and d(1) = '1', "305", "full flags");
    hwn(R_CTRL, 16#28#);
    hrd(R_STAT);
    sb_v.chk(d(5) = '1' and d(2) = '1', "307", "TX and command flush");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C02_no_answer");
    reset;
    cmd(9, F_7E + F_STOP, 1);
    resp(1, 0, "207", "nobody acknowledges 7E");
    wire((S, H7E + 1, P), "207", "7E refused, STOP");
    sb_v.chk(t_high_first >= 1200 ns, "227", "first header slow enough for spike filters");
    hrd(R_IRQ);
    sb_v.chk(d(3 downto 0) = "1001", "304", "RSP and RSP_ERR flags");
    hwr(R_IRQ, x"0000007F");
    hrd(R_IRQ);
    sb_v.chk(d = x"00000000", "304", "flags cleared");
    clr;
    hwn(R_DAA, 16#0108#);
    cmd(0, F_DAA);
    resp(1, 0, "207", "ENTDAA without targets");

    sb_v.tc("TC_C03_entdaa");
    t_en <= "11";
    t_rdy <= "11";
    reset;
    hwn(R_IEN, 4);
    hwn(R_DAA, 16#0A3D#);
    cmd(0, F_DAA);
    resp(0, 2, "211", "two targets");
    sb_v.chk(irq = '1', "304", "DAA interrupt");
    sb_v.chk(t_dav = "11" and t_da(0) = sl(16#3D#, 7) and t_da(1) = sl(16#3F#, 7), "211",
      "addresses assigned, reserved 3E skipped");
    hrd(R_DAA);
    sb_v.chk(d = x"00000840", "211", "next address and remaining count");
    for i in 0 to 1 loop
      hrd(R_ID0);
      sb_v.chk(d = x"0000500" & sl(i+1, 4), "211", "PID low");
      hrd(R_ID1);
      sb_v.chk(d = sl(16#06#, 8) & sl(16#C0# + i, 8) & x"04A1", "211", "PID high, BCR, DCR");
      hrd(R_ID2);
      sb_v.chk(d = x"000000" & '0' & sl(16#3D# + 2*i, 7), "211", "assigned address");
    end loop;
    hrd(R_ACC + 4);
    sb_v.chk(d = x"A0000000", "211", "IBI accept table from BCR");
    hrd(R_PAY + 4);
    sb_v.chk(d = x"A0000000", "211", "IBI payload table from BCR");
    clr;
    cmd(0, F_DAA);
    resp(0, 0, "211", "nobody left");
    hwn(R_IEN, 0);
    sb_v.chk(t_high_first < 60 ns, "227", "later headers at full speed");
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    sb_v.chk(t_dav = "00", "208", "RSTDAA executed");
    hwn(R_DAA, 16#0108#);
    cmd(0, F_DAA);
    resp(7, 1, "213", "one address for two targets");
    sb_v.chk(t_dav = "10", "213", "first target served");
    cmd(0, F_DAA);
    resp(5, 0, "213", "ENTDAA without an address refused");
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    hwn(R_DAA, 16#057D#);
    cmd(0, F_DAA);
    resp(7, 1, "213", "address range used up");
    hrd(R_DAA);
    sb_v.chk(d = x"0000047F", "213", "no legal address left");
    -- Address parity destroyed once, then twice
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    clr;
    hwn(R_DAA, 16#0209#);
    cmd(0, F_DAA);
    inject(100);
    resp(7, 2, "212", "address repeated after a refusal");
    sb_v.chk(t_dav = "11" and t_da(0) = sl(9, 7), "212", "same address used again");
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    clr;
    hwn(R_DAA, 16#0209#);
    cmd(0, F_DAA);
    inject(100);
    inject(183);
    resp(7, 0, "212", "second refusal ends ENTDAA");
    sb_v.chk(t_dav = "00", "212", "no address assigned");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C10_private_write");
    reset;
    daa2;
    n0 := rx_n(0);
    hwn(R_TX, 16#12#);
    hwn(R_TX, 16#FE#);
    hwn(R_TX, 0);
    cmd(8, F_7E + F_STOP, 3);
    resp(0, 3, "202", "write");
    wire((S, H7E, SR, a_w(8), wp(16#12#), wp(16#FE#), wp(0), P), "202", "write with 7E header");
    idle;
    sb_v.chk(rx_n(0) = n0 + 3 and rx_m(0)(n0) = x"12" and rx_m(0)(n0+1) = x"FE"
      and rx_m(0)(n0+2) = x"00", "202", "data received");
    sb_v.chk(t_low_min >= cyc(40) and t_low_min <= cyc(40) + T_CLK and t_high_min > 37 ns
      and t_high_min <= cyc(40) + T_CLK, "200", "push-pull timing as programmed");
    clr;
    hwn(R_TX, 16#34#);
    cmd(9, F_STOP, 1);
    resp(0, 1, "202", "write without 7E");
    wire((S, a_w(9), wp(16#34#), P), "202", "write without 7E header");
    sb_v.tc("TC_C11_timing_registers");
    hwr(R_TPP, x"00150017");
    hwr(R_TOD, x"001A0050");
    hwr(R_TBUS, x"0040001E");
    clr;
    hwn(R_TX, 16#34#);
    cmd(9, F_STOP, 1);
    resp(0, 1, "200", "write with other timing");
    sb_v.chk(t_low_min = 23*T_CLK and t_high_min = 21*T_CLK and t_high_first = 26*T_CLK, "200",
      "times follow the registers");
    hwr(R_TPP, x"00050002");
    clr;
    hwn(R_TX, 16#34#);
    cmd(9, F_STOP, 1);
    resp(0, 1, "200", "write with a low time below the minimum");
    sb_v.chk(t_low_min = 4*T_CLK, "200", "low time never below four clocks");
    reset;
    daa2;

    sb_v.tc("TC_C12_private_read");
    n0 := 16#40#;
    cmd(8, F_7E + F_STOP + F_R, 4);
    resp(0, 4, "203", "read");
    for i in 0 to 3 loop
      rx(n0 + i, "203", "read data");
    end loop;
    wire((S, H7E, SR, a_r(8), 16#81#, 16#83#, 16#85#, 16#87#, SR, P), "204",
      "abort after the requested length");
    t_txn(0) <= 2;
    clr;
    cmd(8, F_STOP + F_R, 5);
    resp(6, 2, "205", "target ends early");
    wire((S, a_r(8), 16#89#, 16#8A#, P), "205", "T=0, STOP");
    rx(16#44#, "205", "byte 1");
    rx(16#45#, "205", "byte 2");
    t_txn(0) <= 1000;
    wait for 50 ns;
    t_txn(0) <= 3;
    cmd(8, F_STOP + F_R, 3);
    resp(0, 3, "205", "target and controller end together");
    t_txn(0) <= 1000;
    hwn(R_CTRL, 16#11#);
    hrd(R_RX);
    sb_v.chk(d(31) = '1', "307", "RX flush");
    -- Kept bus: abort, then next command without STOP
    clr;
    cmd(8, F_R, 1);
    resp(0, 1, "204", "read, bus kept");
    cmd(9, F_R + F_STOP, 1);
    resp(0, 1, "204", "read from the next target");
    wire((S, a_r(8), 16#93#, SR, a_r(9), 16#101#, SR, P), "204", "abort doubles as repeated START");
    rx(16#49#, "204", "target 0");
    rx(16#80#, "204", "target 1");

    sb_v.tc("TC_C13_refusals");
    clr;
    cmd(16#20#, F_7E + F_STOP, 1);
    resp(2, 0, "206", "address refused");
    wire((S, H7E, SR, a_w(16#20#) + 1, P), "206", "STOP after NACK");
    t_txv(0) <= '0';
    cmd(8, F_R + F_STOP, 1);
    resp(2, 0, "206", "read refused");
    t_txv(0) <= '1';
    clr;
    cmd(8, F_R + F_STOP, 0);
    resp(5, 0, "226", "read of length 0");
    cmd(8, F_CCC + F_I2C + F_STOP, 0, 16#90#);
    resp(5, 0, "226", "CCC to an I2C target");
    cmd(8, F_CCC + F_R + F_STOP, 1, 6);
    resp(5, 0, "226", "read with a broadcast CCC");
    cmd(8, F_CCC + F_STOP, 0, 7);
    resp(5, 0, "226", "ENTDAA as a transfer");
    sb_v.chk(wn = 0, "226", "invalid commands leave the bus alone");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C20_ccc");
    clr;
    hwn(R_TX, 16#01#);
    hwn(R_TX, 16#00#);
    cmd(0, F_CCC + F_STOP, 2, 9);
    resp(0, 2, "208", "SETMWL broadcast");
    wire((S, H7E, wp(9), wp(1), wp(0), P), "208", "broadcast CCC with payload");
    clr;
    cmd(8, F_CCC + F_R, 1, 16#8F#);
    resp(0, 1, "209", "GETDCR target 0");
    cmd(9, F_R + F_STOP, 1);
    resp(0, 1, "209", "GETDCR target 1");
    wire((S, H7E, wp(16#8F#), SR, a_r(8), 16#180#, SR, a_r(9), 16#182#, P), "209",
      "direct CCC to two targets");
    rx(16#C0#, "209", "DCR 0");
    rx(16#C1#, "209", "DCR 1");
    clr;
    cmd(8, F_CCC + F_DB + F_R + F_STOP, 1, 16#9A#, 16#81#);
    resp(0, 1, "210", "RSTACT read");
    wire((S, H7E, wp(16#9A#), wp(16#81#), SR, a_r(8), 2, P), "210", "defining byte");
    rx(1, "210", "reset time");
    clr;
    hwn(R_TX, 16#20#);
    cmd(8, F_CCC + F_STOP, 1, 16#88#);
    resp(0, 1, "209", "SETNEWDA");
    wire((S, H7E, wp(16#88#), SR, a_w(8), wp(16#20#), P), "209", "direct SET");
    idle;
    sb_v.chk(t_da(0) = sl(16#10#, 7), "209", "new address used");
    hwn(R_TX, 16#10#);
    cmd(16#10#, F_CCC + F_STOP, 1, 16#88#);
    resp(0, 1, "209", "SETNEWDA back");
    cmd(8, F_CCC + F_R + F_STOP, 1, 16#91#);
    resp(2, 0, "206", "unsupported CCC refused");
    n0 := chip_n(0);
    n1 := per_n(1);
    cmd(0, F_CCC + F_DB, 0, 16#2A#, 2);
    resp(0, 0, "223", "RSTACT, bus kept");
    cmd(0, F_TRST);
    resp(0, 0, "223", "pattern after RSTACT");
    wait for 1 us;
    sb_v.chk(chip_n = (n0 + 1, chip_n(1)) and chip_n(1) > 0 and t_dav = "00", "223",
      "whole-target reset executed");
    cmd(0, F_TRST);
    resp(0, 0, "223", "pattern on an idle bus");
    wait for 1 us;
    sb_v.chk(per_n(1) = n1 + 1, "223", "default peripheral reset executed");

    sb_v.tc("TC_C21_hdr_exit");
    reset;
    daa2;
    cmd(0, F_CCC + F_STOP, 0, 16#20#);
    resp(0, 0, "222", "ENTHDR0");
    cmd(8, F_7E + F_STOP, 0);
    resp(1, 0, "222", "targets silent in HDR");
    clr;
    cmd(0, F_EXIT);
    resp(0, 0, "222", "exit pattern, idle bus");
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "222", "targets answer again");
    cmd(0, F_CCC, 0, 16#21#);
    resp(0, 0, "222", "ENTHDR1, bus kept");
    cmd(0, F_EXIT);
    resp(0, 0, "222", "exit pattern, kept bus");
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "222", "targets answer again");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C30_legacy_i2c");
    reset;
    n0 := rx_n(1);
    hwn(R_TX, 16#3A#);
    hwn(R_TX, 16#C5#);
    clr;
    cmd(16#51#, F_I2C + F_STOP, 2);
    resp(0, 2, "214", "I2C write");
    wire((S, a_w(16#51#), 16#3A#*2, 16#C5#*2, P), "214", "I2C write");
    sb_v.chk(t_low_min >= 1300 ns and t_high_min >= 1200 ns, "214", "I2C timing");
    sb_v.chk(rx_n(1) = n0 + 2 and rx_m(1)(n0) = x"3A" and rx_m(1)(n0+1) = x"C5", "214",
      "data received");
    k0 := 16#81#;
    clr;
    cmd(16#51#, F_I2C + F_R + F_STOP, 3);
    resp(0, 3, "215", "I2C read");
    wire((S, a_r(16#51#), k0*2, k0*2 + 2, k0*2 + 5, P), "215", "ACK, ACK, NACK");
    for i in 0 to 2 loop
      rx(k0 + i, "215", "read data");
    end loop;
    hwn(R_TX, 1);
    hwn(R_TX, 2);
    hwn(R_TX, 3);
    clr;
    cmd(16#51#, F_I2C + F_STOP, 3);
    wait until falls = 21;
    t_rdy(1) <= '0';
    resp(3, 1, "216", "I2C data refused");
    wire((S, a_w(16#51#), 2, 5, P), "216", "STOP after data NACK");
    t_rdy(1) <= '1';
    hwn(R_CTRL, 9);
    clr;
    hwn(R_TX, 16#5A#);
    cmd(16#50#, F_I2C + F_7E + F_STOP, 1);
    resp(0, 1, "214", "I2C write after 7E");
    wire((S, H7E, SR, a_w(16#50#), 16#B4#, P), "214", "I2C write behind a 7E header");
    cmd(16#33#, F_I2C + F_STOP, 1);
    resp(2, 0, "206", "I2C address refused");
    -- A header after a repeated START takes no part in arbitration
    clr;
    hwn(R_TX, 16#77#);
    cmd(16#51#, F_I2C, 1);
    resp(0, 1, "218", "I2C write, bus kept");
    cmd(16#33#, F_I2C + F_R + F_STOP, 1);
    inject(27);
    resp(2, 0, "218", "SDA held low in a header after a repeated START");
    wire((S, a_w(16#51#), 16#77#*2, SR, a_w(16#33#) + 1, P), "218",
      "no request is served after a repeated START");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C40_ibi");
    reset(7);
    daa2;
    hwn(R_IEN, 2);
    hwr(R_IRQ, x"0000007F");
    clr;
    pulse_ibi(0);
    idle;
    sb_v.chk(irq = '1', "304", "IBI interrupt");
    ibi(16#111#, "217", "header word");
    ibi(16#0A0#, "217", "mandatory byte");
    ibi(16#0D1#, "217", "payload 1");
    ibi(16#2D2#, "217", "payload 2, last");
    wire((S, a_r(8), 16#141#, 16#1A3#, 16#1A4#, P), "217", "IBI on an idle bus");
    hwn(R_IEN, 0);
    hwn(R_IMAX, 2);
    clr;
    pulse_ibi(1);
    idle;
    ibi(16#113#, "220", "header word");
    ibi(16#0A1#, "220", "mandatory byte");
    ibi(16#2D1#, "220", "cut after two bytes");
    wire((S, a_r(9), 16#143#, 16#1A3#, SR, P), "220", "payload abort");
    hwn(R_IMAX, 8);
    -- Table says no payload / not accepted
    hwn(R_ACC, 16#100#);
    n0 := ibi_ko_n(1);
    clr;
    pulse_ibi(1);
    idle;
    sb_v.chk(ibi_ko_n(1) = n0 + 1, "219", "refused request");
    wire((S, a_r(9) + 1, P), "219", "NACK and STOP");
    hrd(R_IBI);
    sb_v.chk(d(31) = '1', "219", "nothing stored");
    hwn(R_ACC, 16#300#);
    sb_v.tc("TC_C41_ibi_arbitration");
    n0 := rx_n(1);
    hwn(R_TX, 16#66#);
    clr;
    t_ibi(0) <= '1';
    wait for 100 ns;
    cmd(9, F_7E + F_STOP, 1);
    wait until t_ibid(0) = '1' for 1 ms;
    t_ibi(0) <= '0';
    resp(0, 1, "218", "command after a lost header");
    wire((S, a_r(8), 16#141#, 16#1A3#, 16#1A4#, SR, H7E, SR, a_w(9), wp(16#66#), P), "218",
      "IBI first, then the command");
    sb_v.chk(rx_n(1) = n0 + 1, "218", "data received");
    for i in 0 to 3 loop
      hrd(R_IBI);
    end loop;
    clr;
    hwn(R_IMAX, 1);
    hwn(R_TX, 16#67#);
    t_ibi(0) <= '1';
    wait for 100 ns;
    cmd(9, F_STOP, 1);
    wait until t_ibid(0) = '1' for 1 ms;
    t_ibi(0) <= '0';
    resp(0, 1, "218", "command after an aborted payload");
    wire((S, a_r(8), 16#141#, SR, a_w(9), wp(16#67#), P), "218", "abort doubles as repeated START");
    for i in 0 to 1 loop
      hrd(R_IBI);
    end loop;
    hwn(R_IMAX, 8);
    -- Arbitration lost in the last header bit: the other device sends the same
    -- address with W, a request for the controller role, which is refused
    hwr(R_ACC + 4, x"00080000");             -- 33 may send requests
    clr;
    cmd(16#33#, F_R + F_STOP, 1);
    inject(8);
    resp(2, 0, "218", "read after arbitration was lost in the RnW bit");
    wire((S, a_w(16#33#) + 1, SR, a_r(16#33#) + 1, P), "218", "request refused, then the command");
    hrd(R_IBI);
    sb_v.chk(d(31) = '1', "219", "refused request not stored");
    hwr(R_ACC + 4, x"00000000");
    -- SDA pulled low without a header
    clr;
    inj <= '1';
    wait until falls = 1;
    inj <= '0';
    idle;
    wire((S, 16#1FF#, P), "217", "false request ends with STOP");
    hwn(R_CTRL, 1);
    clr;
    t_ibi(0) <= '1';
    wait for 4 us;
    sb_v.chk(wn = 1, "217", "requests on an idle bus ignored when switched off");
    hwn(R_CTRL, 7);
    wait until t_ibid(0) = '1' for 1 ms;
    t_ibi(0) <= '0';
    idle;
    hwn(R_CTRL, 16#47#);
    hrd(R_IBI);
    sb_v.chk(d(31) = '1', "307", "IBI flush");
    -- Full IBI FIFO: the bus is stalled, then the word is dropped
    sb_v.tc("TC_C42_ibi_overrun");
    t_len <= x"04";
    for i in 0 to 2 loop
      pulse_ibi(0);
      idle;
    end loop;
    hrd(R_STAT);
    sb_v.chk(d(7) = '0', "224", "words waiting");
    hrd(R_IRQ);
    sb_v.chk(d(5) = '1', "224", "IBI_OVF flag");
    n0 := ibi_ko_n(0);
    pulse_ibi(0);
    idle;
    sb_v.chk(ibi_ko_n(0) = n0 + 1, "219", "request refused while the IBI FIFO is full");
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "224", "bus usable after a full IBI FIFO");
    t_len <= x"02";

    sb_v.tc("TC_C43_hot_join");
    reset(3);
    t_hj(1) <= '1';
    wait until t_hjd(1) = '1' for 1 ms;
    t_hj(1) <= '0';
    sb_v.chk(t_ack(1) = '0', "221", "Hot-Join refused");
    idle;
    hwn(R_CTRL, 7);
    wait for 1 us;
    clr;
    t_hj(1) <= '1';
    wait until t_hjd(1) = '1' for 1 ms;
    t_hj(1) <= '0';
    idle;
    ibi(16#304#, "221", "Hot-Join reported");
    wire((S, 8, P), "221", "02/W acknowledged");
    clr;
    hwn(R_DAA, 16#0230#);
    cmd(0, F_DAA);
    resp(7, 2, "221", "address assigned after Hot-Join");
    sb_v.chk(t_high_first >= 1200 ns, "227", "slow header after Hot-Join");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C50_stalls");
    reset;
    daa2;
    hwn(R_TX, 1);
    cmd(8, F_STOP, 2);
    t0 := now;
    resp(4, 1, "224", "write data missing");
    sb_v.chk(now - t0 > 89 us and now - t0 < 95 us, "224", "gives up after 90 us");
    cmd(8, F_R + F_STOP, 18);
    resp(4, 17, "224", "read data not fetched");
    hwn(R_CTRL, 16#11#);
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "224", "bus usable after the stall");
    for i in 0 to 15 loop
      hwn(R_TX, i);
    end loop;
    cmd(8, F_STOP, 20);
    wait for 20 us;
    for i in 16 to 19 loop
      hwn(R_TX, i);
    end loop;
    resp(0, 20, "224", "late data accepted");
    cmd(8, F_R + F_STOP, 20);
    wait for 30 us;
    for i in 0 to 19 loop
      hrd(R_RX);
      wait for 1 us;
    end loop;
    resp(0, 20, "224", "late fetch accepted");
    cmd(8, F_R + F_STOP, 17);
    resp(4, 17, "224", "last byte not fetched");
    hwn(R_CTRL, 16#11#);
    reset;
    for i in 0 to 0 loop
      cmd(16#51#, F_I2C + F_R + F_STOP, 18);
    end loop;
    for i in 0 to 5 loop
      wait for 100 us;
    end loop;
    resp(4, 17, "224", "I2C read data not fetched");
    hwn(R_CTRL, 16#11#);
    daa2;
    for i in 0 to 8 loop
      cmd(8, F_7E + F_STOP, 0);
      wait for 6 us;
    end loop;
    hrd(R_STAT);
    sb_v.chk(d(0) = '1', "305", "controller waits while the response FIFO is full");
    for i in 0 to 8 loop
      resp(0, 0, "305", "no response lost");
    end loop;
    sb_v.tc("TC_C51_bus_hold");
    clr;
    cmd(8, 0, 0);
    resp(0, 0, "225", "bus kept");
    wait for 80 us;
    sb_v.chk(to_x01(scl) = '0' and c_sdaoe = '1' and wn = 2, "225", "SCL low while kept");
    wait for 15 us;
    wire((S, a_w(8), P), "225", "STOP after 90 us");
    hrd(R_IRQ);
    sb_v.chk(d(6) = '1', "225", "HOLD_END flag");
    cmd(8, 0, 0);
    resp(0, 0, "225", "bus kept");
    cmd(8, F_R, 0);
    resp(5, 0, "226", "invalid command on a kept bus");
    cmd(9, F_STOP, 0);
    resp(0, 0, "225", "kept bus used again");

    ------------------------------------------------------------------------
    sb_v.tc("TC_C52_bus_drive");
    sb_v.chk(nx = 0, "201", "no contention in any transfer so far");
    sb_v.chk(c_scloe = '1', "201", "SCL driven push-pull");
    sb_v.tc("TC_C53_corner_cases");
    hwn(R_CTRL, 16#38#);
    reset(7);
    daa2;
    cmd(16#33#, F_I2C + F_7E + F_STOP, 1);
    resp(2, 0, "214", "I2C write behind a fast 7E header refused");
    wire((S, H7E, SR, a_w(16#33#) + 1, P), "214", "I2C write behind a fast 7E header");
    sb_v.chk(t_high_first < 60 ns, "214", "7E header at full speed");
    clr;
    cmd(16#20#, F_7E, 1);
    resp(2, 0, "206", "refusal of a command without STOP");
    wire((S, H7E, SR, a_w(16#20#) + 1, P), "206", "STOP after NACK although not requested");
    t_txn(0) <= 2;
    clr;
    cmd(8, F_R, 5);
    resp(6, 2, "205", "short read, bus kept");
    cmd(9, F_STOP, 0);
    resp(0, 0, "225", "next command on the kept bus");
    sb_v.chk(wn = 7 and wlog(4) = SR and wlog(5) = a_w(9) and wlog(6) = P, "225",
      "repeated START after a short read");
    t_txn(0) <= 1000;
    -- The payload ends exactly at the limit
    hwn(R_IMAX, 3);
    clr;
    pulse_ibi(0);
    idle;
    for i in 0 to 2 loop
      hrd(R_IBI);
    end loop;
    ibi(16#2D2#, "220", "last byte at the limit");
    wire((S, a_r(8), 16#141#, 16#1A3#, 16#1A4#, P), "220", "no abort at the limit");
    hwn(R_IMAX, 8);
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    hwn(R_DAA, 16#0208#);
    cmd(0, F_DAA + F_I2C);
    resp(7, 2, "211", "I2C flag has no effect on ENTDAA");
    -- Nine errors with room for eight responses
    hwr(R_IRQ, x"0000007F");
    for i in 0 to 8 loop
      cmd(16#20#, F_7E + F_STOP, 0);
      wait for 6 us;
    end loop;
    hwr(R_IRQ, x"0000007F");
    wait for 6 us;
    hrd(R_IRQ);
    sb_v.chk(d(3) = '0' and d(0) = '0', "305", "ninth error waits for room");
    resp(2, 0, "305", "response 0 kept");
    wait for 1 us;
    hrd(R_IRQ);
    sb_v.chk(d(3) = '1' and d(0) = '1', "304", "ninth error reported once stored");
    for i in 1 to 8 loop
      resp(2, 0, "305", "response " & integer'image(i) & " kept");
    end loop;
    -- ENTDAA result FIFO full
    reset(7);
    for i in 0 to 3 loop
      cmd(0, F_CCC + F_STOP, 0, 6);
      resp(0, 0, "208", "RSTDAA");
      hwn(R_DAA, 16#0208#);
      cmd(0, F_DAA);
      resp(7, 2, "211", "ENTDAA without reading the results");
    end loop;
    cmd(0, F_CCC + F_STOP, 0, 6);
    resp(0, 0, "208", "RSTDAA");
    hwn(R_DAA, 16#0208#);
    cmd(0, F_DAA);
    resp(5, 0, "305", "ENTDAA refused while the result FIFO is full");
    sb_v.chk(t_dav = "00", "305", "no address assigned without room for the result");
    for i in 0 to 7 loop
      hrd(R_ID2);
      sb_v.chk(d(31) = '0' and d(6 downto 0) = sl(8 + i mod 2, 7), "305", "result kept");
    end loop;
    -- Hot-Join while the IBI FIFO is full
    hwn(R_DAA, 16#0108#);
    cmd(0, F_DAA);
    resp(7, 1, "213", "one address for two targets");
    t_len <= x"04";
    for i in 0 to 2 loop
      pulse_ibi(0);
      idle;
    end loop;
    n0 := ibi_ko_n(1);
    t_hj(1) <= '1';
    wait until t_hjd(1) = '1' for 1 ms;
    t_hj(1) <= '0';
    idle;
    sb_v.chk(ibi_ko_n(1) = n0 + 1, "219", "Hot-Join refused while the IBI FIFO is full");
    t_len <= x"02";
    hwn(R_CTRL, 16#78#);
    reset;
    daa2;

    sb_v.tc("TC_C60_state_upset");
    xcheck <= false;
    for k in 0 to 63 loop
      c6 := sl(k, 6);
      if (xor c6) = '0' or unsigned(c6(5 downto 1)) > 28 then
        hwr(R_IRQ, x"0000007F");
        upset(false, c6);
        wait for 1 us;
        hrd(R_IRQ);
        k0 := to_integer(unsigned(d(4 downto 4)));
        cmd(8, F_7E + F_STOP, 0);
        resp(0, 0, "401", "command after illegal state " & hx("00" & c6));
        sb_v.chk(k0 = 1, "401", "illegal state " & hx("00" & c6) & " reported");
      end if;
    end loop;
    for k in 0 to 15 loop
      c6 := sl(k, 6);
      if (xor c6) = '0' or k = 14 then
        hwr(R_IRQ, x"0000007F");
        upset(true, c6);
        wait for 1 us;
        hrd(R_IRQ);
        k0 := to_integer(unsigned(d(4 downto 4)));
        cmd(8, F_7E + F_STOP, 0);
        resp(0, 0, "402", "command after illegal bit state " & hx("00" & c6));
        sb_v.chk(k0 = 1, "402", "illegal bit state " & hx("00" & c6) & " reported");
      end if;
    end loop;
    -- Upset in the middle of a transfer
    for i in 0 to 3 loop
      hwn(R_TX, 0);
    end loop;
    clr;
    cmd(8, F_STOP, 4);
    wait until falls = 14;
    upset(false, "000000");
    wait for 5 us;
    hwn(R_CTRL, 16#28#);
    wait for 1 us;
    hwn(R_CTRL, 1);
    wait for 2 us;
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "401", "transfer after disable and enable");
    hwn(R_CTRL, 9);
    for i in 0 to 3 loop
      hwn(R_TX, 0);
    end loop;
    clr;
    cmd(8, F_STOP, 4);
    wait until falls = 14;
    upset(true, "000000");
    wait for 5 us;
    hwn(R_CTRL, 16#28#);
    wait for 1 us;
    hwn(R_CTRL, 1);
    wait for 2 us;
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "402", "transfer after disable and enable");
    hwn(R_CTRL, 9);
    -- The same with IBI service on: no request may be served on the busy bus
    for i in 0 to 3 loop
      hwn(R_TX, 0);
    end loop;
    hwn(R_CTRL, 3);
    clr;
    cmd(8, F_STOP, 4);
    wait until falls = 14;
    upset(false, "000000");
    wait for 5 us;
    hrd(R_IBI);
    sb_v.chk(d(31) = '1', "401", "no request recorded after an upset");
    hwn(R_CTRL, 16#28#);
    wait for 1 us;
    hwn(R_CTRL, 1);
    wait for 2 us;
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "401", "transfer after an upset with IBI service on");

    sb_v.tc("TC_C61_reset_and_disable");
    -- Disable at any time: single clocks around the start, then the whole frame
    for k in 0 to 159 loop
      hwn(R_CTRL, 1);
      wait for 2 us;
      hwn(R_TX, 16#5A#);
      if k mod 2 = 0 then
        cmd(8, F_7E + F_STOP, 1);
      else
        cmd(8, F_7E + F_R + F_STOP, 2);
      end if;
      if k < 80 then
        wait for (k/2) * T_CLK;
      else
        wait for (k - 79) * 61 * T_CLK / 2;
      end if;
      hwn(R_CTRL, 0);
      wait for 4*T_CLK;
      sb_v.chk(c_sdaoe = '0' and c_scloe = '0', "309", "bus released, point " & integer'image(k));
      hwn(R_CTRL, 16#78#);
      wait for 1 us;
    end loop;
    hwn(R_CTRL, 1);
    wait for 2 us;
    -- A cut header can look like TE0 to a target: end it as the user guide says
    cmd(0, F_EXIT);
    resp(0, 0, "309", "HDR Exit Pattern after enable");
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "309", "transfer after enable");
    -- Every state once
    recover;
    for k in 0 to 23 loop
      case k is
        when 0 to 4 | 15 | 22 =>
          hwn(R_TX, 16#5A#);
          cmd(8, F_7E + F_STOP, 1);
        when 5 to 7 =>
          cmd(8, F_7E + F_R + F_STOP, 2);
        when 8 to 12 =>
          cmd(0, F_CCC + F_STOP, 0, 6);
          idle_rsp;
          hwn(R_DAA, 16#0208#);
          cmd(0, F_DAA);
        when 13 | 14 | 23 =>
          cmd(0, F_EXIT);
        when 16 to 20 =>
          t_ibi(0) <= '1';
        when 21 =>
          cmd(8, F_R + F_STOP, 18);
        when others =>
          null;
      end case;
      case k is
        when 0  => disable_in("DECODE", "111000");
        when 1  => disable_in("BEGIN", "000100");
        when 2  => disable_in("HEAD_ACK", "001011");
        when 3  => disable_in("WLOAD", "001110");
        when 4  => disable_in("WDATA", "010000");
        when 5  => disable_in("RDATA", "010011");
        when 6  => disable_in("RT", "010101");
        when 7  => disable_in("RPUSH", "010110");
        when 8  => disable_in("DAA_ID", "011010");
        when 9  => disable_in("DAA_ADR", "011100");
        when 10 => disable_in("DAA_ACK", "011111");
        when 11 => disable_in("DAA_NEXT", "100000");
        when 12 => disable_in("DAA_CHK", "100011");
        when 13 => disable_in("PAT_START", "110001");
        when 14 => disable_in("PAT", "110010");
        when 15 => disable_in("bit engine COND", "001000", true);
        when 16 => disable_in("IBI_DEC", "100101");
        when 17 => disable_in("IBI_ACK", "100110");
        when 18 => disable_in("IBI_PUSH", "101001");
        when 19 => disable_in("IBI_DATA", "101010");
        when 20 => disable_in("IBI_T", "101100");
        when 21 => disable_in("RABORT", "011001");
        when 22 => disable_in("START", "000111");
        when others => disable_in("bit engine PAT", "001101", true);
      end case;
    end loop;
    cmd(0, F_CCC + F_STOP, 1, 1);
    disable_in("CODE", "001101");
    t_ibi(0) <= '1';
    disable_in("IBI_END", "101111");
    cmd(8, 0, 0);
    disable_in("HOLD", "000010");
    cmd(8, F_7E + F_STOP, 0);
    resp(0, 0, "309", "transfer after all disables");
    for i in 0 to 3 loop
      hwn(R_TX, 0);
    end loop;
    clr;
    cmd(8, F_STOP, 4);
    wait until falls = 14;
    wait for 7 ns;
    rst_n <= '0';
    wait for 1 ns;
    sb_v.chk(c_sdaoe = '0' and c_scloe = '0', "002", "bus released without a clock edge");
    reset;
    daa2;
    for i in 0 to 3 loop
      hwn(R_TX, 0);
    end loop;
    clr;
    cmd(8, F_STOP, 4);
    wait until falls = 14;
    hwn(R_CTRL, 0);
    wait for 4*T_CLK;
    sb_v.chk(c_sdaoe = '0' and c_scloe = '0', "309", "bus released by disable");

    sb_v.summary("tb_controller");
    stop_sim <= true;
    wait;
  end process p_test;
end architecture sim;
