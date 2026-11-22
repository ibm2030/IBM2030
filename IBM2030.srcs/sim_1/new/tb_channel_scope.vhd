-- Testbench for channel_scope: CPU model -> channel_scope -> channel_peripheral
-- (device 0D) -> channel_terminator. The CPU side runs on its own clock so the
-- scope's synchroniser and settling filter see asynchronous changes.
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_channel_scope is
end tb_channel_scope;

architecture sim of tb_channel_scope is
    constant DEV : std_logic_vector(7 downto 0) := x"0D";
    constant DEPTH : integer := 64;

    -- CPU side of the scope
    signal adr_out, cmd_out, srv_out, sel_out, opl_out : std_logic := '0';
    signal bus_out : std_logic_vector(8 downto 0) := (others => '0');
    signal adr_in, sta_in, srv_in, opl_in, sel_in, req_in, mtr_in : std_logic;
    signal bus_in : std_logic_vector(8 downto 0);
    -- scope -> peripheral
    signal p_adr_out, p_cmd_out, p_srv_out, p_opl_out, p_hld_out, p_sel_out, p_sup_out, p_mtr_out, p_clk_out : std_logic;
    signal p_adr_in, p_sta_in, p_srv_in, p_opl_in, p_sel_in, p_req_in, p_mtr_in : std_logic;
    signal p_bus_out, p_bus_in : std_logic_vector(8 downto 0);
    -- peripheral -> terminator
    signal t_adr_out, t_cmd_out, t_srv_out, t_opl_out, t_hld_out, t_sel_out, t_sup_out, t_mtr_out, t_clk_out : std_logic;
    signal t_adr_in, t_sta_in, t_srv_in, t_opl_in, t_sel_in, t_req_in, t_mtr_in : std_logic;
    signal t_bus_out, t_bus_in : std_logic_vector(8 downto 0);

    -- AXI to the scope
    signal clk : std_logic := '0';
    signal aresetn : std_logic := '0';
    signal awaddr, araddr : std_logic_vector(16 downto 0) := (others => '0');
    signal awvalid, wvalid, bready, arvalid, rready : std_logic := '0';
    signal awready, wready, bvalid, arready, rvalid : std_logic;
    signal wdata, rdata : std_logic_vector(31 downto 0);
    signal wstrb : std_logic_vector(3 downto 0) := "1111";
    signal bresp, rresp : std_logic_vector(1 downto 0);
    signal irq : std_logic;
    -- peripheral AXI, idle
    signal p_awready, p_wready, p_bvalid, p_arready, p_rvalid, p_irq : std_logic;
    signal p_rdata : std_logic_vector(31 downto 0);
    signal p_bresp, p_rresp : std_logic_vector(1 downto 0);

    signal done_sim : boolean := false;
    signal cpu_go : integer := 0;      -- number of Test I/Os the CPU should do
    signal cpu_done : integer := 0;

    function to_bus(d : std_logic_vector(7 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(8 downto 0); variable p : std_logic := '1';
    begin
        for i in 0 to 7 loop r(i) := d(7-i); p := p xor d(7-i); end loop;
        r(8) := p; return r;
    end function;
    function hex(v : std_logic_vector) return string is
        constant h : string(1 to 16) := "0123456789ABCDEF";
        variable r : string(1 to v'length/4);
        variable x : std_logic_vector(v'length-1 downto 0) := v;
    begin
        for i in r'range loop
            r(i) := h(to_integer(unsigned(x(v'length-1-4*(i-1) downto v'length-4*i)))+1);
        end loop; return r;
    end function;
begin
    clk <= not clk after 10 ns when not done_sim;   -- 50 MHz AXI clock

    scope: entity work.channel_scope
        generic map (DEPTH => DEPTH, CLK_FREQ_MHZ => 50)
        port map (
            CPU_ADR_OUT => adr_out, CPU_ADR_IN => adr_in, CPU_CMD_OUT => cmd_out, CPU_STA_IN => sta_in,
            CPU_SRV_OUT => srv_out, CPU_SRV_IN => srv_in, CPU_OPL_OUT => opl_out, CPU_OPL_IN => opl_in,
            CPU_HLD_OUT => '0', CPU_SEL_OUT => sel_out, CPU_SEL_IN => sel_in, CPU_SUP_OUT => '0',
            CPU_REQ_IN => req_in, CPU_MTR_OUT => '0', CPU_MTR_IN => mtr_in, CPU_CLK_OUT => '0',
            CPU_BUS_OUT => bus_out, CPU_BUS_IN => bus_in,
            CHAN_ADR_OUT => p_adr_out, CHAN_ADR_IN => p_adr_in, CHAN_CMD_OUT => p_cmd_out, CHAN_STA_IN => p_sta_in,
            CHAN_SRV_OUT => p_srv_out, CHAN_SRV_IN => p_srv_in, CHAN_OPL_OUT => p_opl_out, CHAN_OPL_IN => p_opl_in,
            CHAN_HLD_OUT => p_hld_out, CHAN_SEL_OUT => p_sel_out, CHAN_SEL_IN => p_sel_in, CHAN_SUP_OUT => p_sup_out,
            CHAN_REQ_IN => p_req_in, CHAN_MTR_OUT => p_mtr_out, CHAN_MTR_IN => p_mtr_in, CHAN_CLK_OUT => p_clk_out,
            CHAN_BUS_OUT => p_bus_out, CHAN_BUS_IN => p_bus_in,
            s_axi_aclk => clk, s_axi_aresetn => aresetn,
            s_axi_awaddr => awaddr, s_axi_awprot => "000", s_axi_awvalid => awvalid, s_axi_awready => awready,
            s_axi_wdata => wdata, s_axi_wstrb => wstrb, s_axi_wvalid => wvalid, s_axi_wready => wready,
            s_axi_bresp => bresp, s_axi_bvalid => bvalid, s_axi_bready => bready,
            s_axi_araddr => araddr, s_axi_arprot => "000", s_axi_arvalid => arvalid, s_axi_arready => arready,
            s_axi_rdata => rdata, s_axi_rresp => rresp, s_axi_rvalid => rvalid, s_axi_rready => rready,
            irq => irq);

    dev0d: entity work.channel_peripheral
        generic map (DEVICE_ADDRESS => DEV, BUFFER_SIZE => 64, HIGH_PRIORITY => true,
                     BYTE_TRANSFER_TIME => 1250, CLK_FREQ_MHZ => 50)
        port map (
            CPU_ADR_OUT => p_adr_out, CPU_ADR_IN => p_adr_in, CPU_CMD_OUT => p_cmd_out, CPU_STA_IN => p_sta_in,
            CPU_SRV_OUT => p_srv_out, CPU_SRV_IN => p_srv_in, CPU_OPL_OUT => p_opl_out, CPU_OPL_IN => p_opl_in,
            CPU_HLD_OUT => p_hld_out, CPU_SEL_OUT => p_sel_out, CPU_SEL_IN => p_sel_in, CPU_SUP_OUT => p_sup_out,
            CPU_REQ_IN => p_req_in, CPU_MTR_OUT => p_mtr_out, CPU_MTR_IN => p_mtr_in, CPU_CLK_OUT => p_clk_out,
            CPU_BUS_OUT => p_bus_out, CPU_BUS_IN => p_bus_in,
            CHAN_ADR_OUT => t_adr_out, CHAN_ADR_IN => t_adr_in, CHAN_CMD_OUT => t_cmd_out, CHAN_STA_IN => t_sta_in,
            CHAN_SRV_OUT => t_srv_out, CHAN_SRV_IN => t_srv_in, CHAN_OPL_OUT => t_opl_out, CHAN_OPL_IN => t_opl_in,
            CHAN_HLD_OUT => t_hld_out, CHAN_SEL_OUT => t_sel_out, CHAN_SEL_IN => t_sel_in, CHAN_SUP_OUT => t_sup_out,
            CHAN_REQ_IN => t_req_in, CHAN_MTR_OUT => t_mtr_out, CHAN_MTR_IN => t_mtr_in, CHAN_CLK_OUT => t_clk_out,
            CHAN_BUS_OUT => t_bus_out, CHAN_BUS_IN => t_bus_in,
            s_axi_aclk => clk, s_axi_aresetn => aresetn,
            s_axi_awaddr => (others => '0'), s_axi_awprot => "000", s_axi_awvalid => '0', s_axi_awready => p_awready,
            s_axi_wdata => (others => '0'), s_axi_wstrb => "0000", s_axi_wvalid => '0', s_axi_wready => p_wready,
            s_axi_bresp => p_bresp, s_axi_bvalid => p_bvalid, s_axi_bready => '1',
            s_axi_araddr => (others => '0'), s_axi_arprot => "000", s_axi_arvalid => '0', s_axi_arready => p_arready,
            s_axi_rdata => p_rdata, s_axi_rresp => p_rresp, s_axi_rvalid => p_rvalid, s_axi_rready => '1',
            irq => p_irq);

    term: entity work.channel_terminator
        port map (
            CPU_ADR_OUT => t_adr_out, CPU_ADR_IN => t_adr_in, CPU_CMD_OUT => t_cmd_out, CPU_STA_IN => t_sta_in,
            CPU_SRV_OUT => t_srv_out, CPU_SRV_IN => t_srv_in, CPU_OPL_OUT => t_opl_out, CPU_OPL_IN => t_opl_in,
            CPU_HLD_OUT => t_hld_out, CPU_SEL_OUT => t_sel_out, CPU_SEL_IN => t_sel_in, CPU_SUP_OUT => t_sup_out,
            CPU_REQ_IN => t_req_in, CPU_MTR_OUT => t_mtr_out, CPU_MTR_IN => t_mtr_in, CPU_CLK_OUT => t_clk_out,
            CPU_BUS_OUT => t_bus_out, CPU_BUS_IN => t_bus_in);

    ------------------------------------------------------------------
    -- CPU: Test I/O to device 0D each time cpu_go is incremented.
    -- Signal changes are at odd times (not aligned with the AXI clock).
    ------------------------------------------------------------------
    CPU: process
        variable n : integer := 0;
    begin
        wait for 1 us;
        opl_out <= '1';
        loop
            if cpu_go <= n then
                wait until cpu_go > n;
            end if;
            n := n + 1;
            bus_out <= to_bus(DEV);
            wait for 103 ns;
            adr_out <= '1';
            wait for 301 ns;
            sel_out <= '1';
            wait until adr_in = '1' for 20 us;
            assert adr_in = '1' report "CPU: no Address In" severity failure;
            sel_out <= '0';
            wait for 207 ns;
            adr_out <= '0';
            bus_out <= to_bus(x"00");          -- Test I/O
            wait for 101 ns;
            cmd_out <= '1';
            wait until adr_in = '0' for 20 us;
            wait for 99 ns;
            cmd_out <= '0';
            wait until sta_in = '1' for 20 us;
            assert sta_in = '1' report "CPU: no Status In" severity failure;
            wait for 53 ns;
            srv_out <= '1';
            wait until sta_in = '0' for 20 us;
            srv_out <= '0';
            wait until opl_in = '0' for 20 us;
            wait for 1 us;
            cpu_done <= n;
        end loop;
    end process;

    ------------------------------------------------------------------
    -- PS: drives the scope over AXI and checks the captures
    ------------------------------------------------------------------
    PS: process
        constant R_CONFIG : integer := 16#00#;
        constant R_CONTROL : integer := 16#04#;
        constant R_STATUS : integer := 16#08#;
        constant R_POSTTRIG : integer := 16#0C#;
        constant R_WRPTR : integer := 16#10#;
        constant R_TRIGPTR : integer := 16#14#;
        constant R_MASK0 : integer := 16#18#;
        constant R_VALUE0 : integer := 16#1C#;
        constant R_LIVE0 : integer := 16#28#;
        constant BUF : integer := 16#10000#;
        -- word 0 bits
        constant ADR_OUT_B : integer := 9;
        constant CMD_OUT_B : integer := 10;
        constant SRV_OUT_B : integer := 11;
        constant OPL_OUT_B : integer := 12;
        constant SEL_OUT_B : integer := 14;
        constant ADR_IN_B : integer := 18;
        constant STA_IN_B : integer := 19;
        constant OPL_IN_B : integer := 21;

        variable d, w0, w1, st : std_logic_vector(31 downto 0);
        variable n, wp, tp, first, idx, nent, found : integer;
        variable errors : integer := 0;

        procedure wr(a : integer; v : std_logic_vector(31 downto 0)) is
        begin
            wait until rising_edge(clk);
            awaddr <= std_logic_vector(to_unsigned(a, 17)); wdata <= v;
            awvalid <= '1'; wvalid <= '1'; bready <= '1';
            loop
                wait until rising_edge(clk);
                if awready = '1' then awvalid <= '0'; wvalid <= '0'; end if;
                exit when bvalid = '1';
            end loop;
            awvalid <= '0'; wvalid <= '0'; bready <= '0';
        end procedure;
        procedure rd(a : integer; v : out std_logic_vector(31 downto 0)) is
        begin
            wait until rising_edge(clk);
            araddr <= std_logic_vector(to_unsigned(a, 17));
            arvalid <= '1'; rready <= '1';
            loop
                wait until rising_edge(clk);
                if arready = '1' then arvalid <= '0'; end if;
                exit when rvalid = '1';
            end loop;
            v := rdata;
            arvalid <= '0'; rready <= '0';
        end procedure;
        procedure check(ok : boolean; msg : string) is
        begin
            if not ok then
                report "FAIL: " & msg severity error;
                errors := errors + 1;
            end if;
        end procedure;
        procedure do_tio(count : integer) is
        begin
            cpu_go <= cpu_go + count;
            wait until cpu_done = cpu_go for 1 ms;
            check(cpu_done = cpu_go, "CPU Test I/O did not finish");
        end procedure;
        procedure wait_done is
        begin
            for i in 1 to 1000 loop
                rd(R_STATUS, st);
                exit when st(2) = '1';
                wait for 1 us;
            end loop;
        end procedure;
        -- Print the capture in time order
        procedure list is
            variable t : integer := 0;
        begin
            rd(R_STATUS, st);
            rd(R_WRPTR, d); wp := to_integer(unsigned(d(15 downto 0)));
            nent := to_integer(unsigned(st(31 downto 16)));
            if st(3) = '1' then first := wp; else first := 0; end if;
            for i in 0 to nent - 1 loop
                idx := (first + i) mod DEPTH;
                rd(BUF + 8 * idx, w0);
                rd(BUF + 8 * idx + 4, w1);
                t := t + to_integer(unsigned(w1(31 downto 10)));
                report "  [" & integer'image(idx) & "] t=" & integer'image(t)
                     & " BO=" & hex(w0(7 downto 0)) & " out=" & hex("000" & w0(17 downto 9))
                     & " BI=" & hex(w1(7 downto 0)) & " in=" & hex("0" & w0(24 downto 18))
                     & " trig=" & std_logic'image(w1(9));
            end loop;
        end procedure;
    begin
        wait for 200 ns;
        aresetn <= '1';
        wait for 2 us;

        report "TEST 1: CONFIG and reset values";
        rd(R_CONFIG, d);
        check(d = x"01320040", "CONFIG " & hex(d));
        rd(R_POSTTRIG, d);
        check(unsigned(d) = DEPTH / 2, "POSTTRIG reset " & hex(d));
        rd(R_STATUS, d);
        check(d = x"00000000", "STATUS reset " & hex(d));
        rd(R_LIVE0, d);
        check(d(OPL_OUT_B) = '1' and d(ADR_OUT_B) = '0', "LIVE0 " & hex(d));

        report "TEST 2: trigger at once (masks 0), one Test I/O, then STOP";
        wr(R_POSTTRIG, std_logic_vector(to_unsigned(DEPTH, 32)));
        wr(R_CONTROL, x"00000001");                 -- ARM
        wait for 1 us;
        rd(R_STATUS, st);
        check(st(0) = '1' and st(1) = '1' and st(2) = '0', "running+triggered " & hex(st));
        do_tio(1);
        wr(R_CONTROL, x"00000002");                 -- STOP
        rd(R_STATUS, st);
        check(st(0) = '0' and st(2) = '1', "STOP: done " & hex(st));
        list;
        rd(R_TRIGPTR, d);
        check(unsigned(d) = 0, "TRIGPTR " & hex(d));
        rd(BUF, w0); rd(BUF + 4, w1);
        check(w1(9) = '1' and w1(31 downto 10) = (31 downto 10 => '0'), "first entry: trigger, delta 0");
        -- Expected events: Address Out with 0D, Address In with 0D, Command Out
        -- with 00, Status In with 00, Service Out; every entry differs from the last
        found := 0;
        for i in 1 to nent - 1 loop
            rd(BUF + 8 * i, w0); rd(BUF + 8 * i + 4, w1);
            if w0(ADR_OUT_B) = '1' and w0(SEL_OUT_B) = '1' and w0(7 downto 0) = DEV then found := found + 1; end if;
            if w0(ADR_IN_B) = '1' and w1(7 downto 0) = DEV and w0(OPL_IN_B) = '1' then found := found + 10; end if;
            if w0(CMD_OUT_B) = '1' and w0(7 downto 0) = x"00" then found := found + 100; end if;
            if w0(STA_IN_B) = '1' and w0(SRV_OUT_B) = '1' and w1(7 downto 0) = x"00" then found := found + 1000; end if;
            check(w1(31 downto 10) /= (31 downto 10 => '0'), "zero delta at entry " & integer'image(i));
            -- Bus parity must be odd in every settled sample
            check((w0(0) xor w0(1) xor w0(2) xor w0(3) xor w0(4) xor w0(5) xor w0(6) xor w0(7) xor w0(8)) = '1',
                  "Bus Out parity at entry " & integer'image(i));
        end loop;
        check(found >= 1111 and (found mod 10) >= 1 and ((found / 10) mod 10) >= 1 and ((found / 100) mod 10) >= 1,
              "Test I/O events not all seen (" & integer'image(found) & ")");

        report "TEST 3: edge trigger on Command Out with Bus Out 00, POSTTRIG 4, irq";
        wr(R_MASK0, x"000005FF");                   -- CMD_OUT + Bus Out byte and parity
        wr(R_VALUE0, x"00000500");                  -- CMD_OUT=1, byte 00, parity 1
        wr(R_POSTTRIG, x"00000004");
        wr(R_CONTROL, x"00000301");                 -- ARM, EDGE, IRQ_EN
        wait for 1 us;
        rd(R_STATUS, st);
        check(st(0) = '1' and st(1) = '0', "armed, not triggered " & hex(st));
        check(irq = '0', "irq before trigger");
        do_tio(1);
        wait_done;
        check(st(2) = '1' and st(1) = '1' and st(0) = '0', "edge trigger done " & hex(st));
        check(irq = '1', "irq with DONE and IRQ_EN");
        list;
        rd(R_TRIGPTR, d); tp := to_integer(unsigned(d));
        rd(R_WRPTR, d); wp := to_integer(unsigned(d));
        check((wp - tp) mod DEPTH = 4, "4 entries from the trigger: wp " & integer'image(wp) & " tp " & integer'image(tp));
        rd(BUF + 8 * tp, w0); rd(BUF + 8 * tp + 4, w1);
        check(w1(9) = '1' and w0(CMD_OUT_B) = '1' and w0(7 downto 0) = x"00", "trigger entry " & hex(w0));
        check(tp >= 3, "pre-trigger entries (Address Out phase) " & integer'image(tp));
        rd(BUF, w0);
        check(w0(ADR_OUT_B) = '0', "first entry before Address Out");

        report "TEST 4: ARM clears DONE and irq; no trigger without a match";
        wr(R_MASK0, x"000001FF");
        wr(R_VALUE0, x"000001AA");                  -- Bus Out AA never appears (parity 1 is wrong too)
        wr(R_CONTROL, x"00000301");
        wait for 200 ns;
        check(irq = '0', "irq cleared by ARM");
        do_tio(1);
        rd(R_STATUS, st);
        check(st(0) = '1' and st(1) = '0' and st(2) = '0', "still waiting " & hex(st));

        report "TEST 5: wrap around, then FORCE";
        do_tio(5);
        rd(R_STATUS, st);
        check(st(3) = '1' and unsigned(st(31 downto 16)) = DEPTH, "wrapped, full " & hex(st));
        wr(R_POSTTRIG, x"00000002");
        wr(R_CONTROL, x"00000304");                 -- FORCE (keeps EDGE, IRQ_EN)
        wait for 1 us;
        rd(R_STATUS, st);
        check(st(1) = '1' and st(2) = '0', "forced: waits for the next change " & hex(st));
        do_tio(1);                                  -- the entry after the trigger
        wait_done;
        check(st(1) = '1' and st(2) = '1', "forced trigger done " & hex(st));
        rd(R_TRIGPTR, d); tp := to_integer(unsigned(d));
        rd(R_WRPTR, d); wp := to_integer(unsigned(d));
        check((wp - tp) mod DEPTH = 2, "2 entries from the forced trigger");

        report "TEST 6: POSTTRIG 0 counts as 1, register reads";
        wr(R_MASK0, x"00000000");
        wr(R_CONTROL, x"00000000");
        rd(R_CONTROL, d);
        check(d = x"00000000", "CONTROL readback " & hex(d));
        wr(R_POSTTRIG, x"00000000");
        wr(R_CONTROL, x"00000001");
        wait for 1 us;
        rd(R_STATUS, st);
        check(st(2) = '1' and unsigned(st(31 downto 16)) = 1, "single entry " & hex(st));
        rd(16#30#, d);
        check(d = x"00000000", "reserved reads 0");
        rd(BUF + 8 * DEPTH, d);
        check(d = x"00000000", "beyond DEPTH reads 0");

        if errors = 0 then
            report "ALL TESTS PASSED";
        else
            report integer'image(errors) & " ERRORS" severity error;
        end if;
        done_sim <= true;
        wait;
    end process;
end sim;
