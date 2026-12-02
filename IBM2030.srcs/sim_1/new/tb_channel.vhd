library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_channel is
    generic (HIGH_PRI : boolean := true);
end tb_channel;

architecture sim of tb_channel is
    constant DEV : std_logic_vector(7 downto 0) := x"0D";

    -- channel (CPU side)
    signal adr_out, cmd_out, srv_out, sel_out, opl_out : std_logic := '0';
    signal bus_out : std_logic_vector(8 downto 0) := (others => '0');
    signal adr_in, sta_in, srv_in, opl_in, sel_in, req_in, mtr_in : std_logic;
    signal bus_in : std_logic_vector(8 downto 0);
    -- between peripheral and terminator
    signal t_adr_out, t_cmd_out, t_srv_out, t_opl_out, t_hld_out, t_sel_out, t_sup_out, t_mtr_out, t_clk_out : std_logic;
    signal t_adr_in, t_sta_in, t_srv_in, t_opl_in, t_sel_in, t_req_in, t_mtr_in : std_logic;
    signal t_bus_out, t_bus_in : std_logic_vector(8 downto 0);

    -- AXI
    signal clk : std_logic := '0';
    signal aresetn : std_logic := '0';
    signal awaddr, araddr : std_logic_vector(13 downto 0) := (others => '0');
    signal awvalid, wvalid, bready, arvalid, rready : std_logic := '0';
    signal awready, wready, bvalid, arready, rvalid : std_logic;
    signal wdata, rdata : std_logic_vector(31 downto 0);
    signal wstrb : std_logic_vector(3 downto 0) := "1111";
    signal bresp, rresp : std_logic_vector(1 downto 0);
    signal irq : std_logic;

    signal done_sim : boolean := false;
    signal cpu_step : integer := 0;     -- tells the PS model how far the CPU model has got

    function to_bus(d : std_logic_vector(7 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(8 downto 0); variable p : std_logic := '1';
    begin
        for i in 0 to 7 loop r(i) := d(7-i); p := p xor d(7-i); end loop;
        r(8) := p; return r;
    end function;
    function from_bus(b : std_logic_vector(8 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(7 downto 0);
    begin
        for i in 0 to 7 loop r(7-i) := b(i); end loop; return r;
    end function;
    function parity_ok(b : std_logic_vector(8 downto 0)) return boolean is
        variable p : std_logic := '0';
    begin
        for i in 0 to 8 loop p := p xor b(i); end loop; return p = '1';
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

    -- results passed from the CPU process
    type byte_array is array (0 to 15) of std_logic_vector(7 downto 0);
    shared variable in_bytes : byte_array;
    shared variable n_in : integer := 0;
    shared variable n_out : integer := 0;   -- output bytes sent in this operation
begin
    clk <= not clk after 10 ns when not done_sim;   -- 50 MHz

    dut: entity work.channel_peripheral
        generic map (DEVICE_ADDRESS => DEV, BUFFER_SIZE => 64, HIGH_PRIORITY => HIGH_PRI,
                     BYTE_TRANSFER_TIME => 1250, CLK_FREQ_MHZ => 50)
        port map (
            CPU_ADR_OUT => adr_out, CPU_ADR_IN => adr_in, CPU_CMD_OUT => cmd_out, CPU_STA_IN => sta_in,
            CPU_SRV_OUT => srv_out, CPU_SRV_IN => srv_in, CPU_OPL_OUT => opl_out, CPU_OPL_IN => opl_in,
            CPU_HLD_OUT => '0', CPU_SEL_OUT => sel_out, CPU_SEL_IN => sel_in, CPU_SUP_OUT => '0',
            CPU_REQ_IN => req_in, CPU_MTR_OUT => '0', CPU_MTR_IN => mtr_in, CPU_CLK_OUT => '0',
            CPU_BUS_OUT => bus_out, CPU_BUS_IN => bus_in,
            CHAN_ADR_OUT => t_adr_out, CHAN_ADR_IN => t_adr_in, CHAN_CMD_OUT => t_cmd_out, CHAN_STA_IN => t_sta_in,
            CHAN_SRV_OUT => t_srv_out, CHAN_SRV_IN => t_srv_in, CHAN_OPL_OUT => t_opl_out, CHAN_OPL_IN => t_opl_in,
            CHAN_HLD_OUT => t_hld_out, CHAN_SEL_OUT => t_sel_out, CHAN_SEL_IN => t_sel_in, CHAN_SUP_OUT => t_sup_out,
            CHAN_REQ_IN => t_req_in, CHAN_MTR_OUT => t_mtr_out, CHAN_MTR_IN => t_mtr_in, CHAN_CLK_OUT => t_clk_out,
            CHAN_BUS_OUT => t_bus_out, CHAN_BUS_IN => t_bus_in,
            s_axi_aclk => clk, s_axi_aresetn => aresetn,
            s_axi_awaddr => awaddr, s_axi_awprot => "000", s_axi_awvalid => awvalid, s_axi_awready => awready,
            s_axi_wdata => wdata, s_axi_wstrb => wstrb, s_axi_wvalid => wvalid, s_axi_wready => wready,
            s_axi_bresp => bresp, s_axi_bvalid => bvalid, s_axi_bready => bready,
            s_axi_araddr => araddr, s_axi_arprot => "000", s_axi_arvalid => arvalid, s_axi_arready => arready,
            s_axi_rdata => rdata, s_axi_rresp => rresp, s_axi_rvalid => rvalid, s_axi_rready => rready,
            irq => irq);

    term: entity work.channel_terminator
        port map (
            CPU_ADR_OUT => t_adr_out, CPU_ADR_IN => t_adr_in, CPU_CMD_OUT => t_cmd_out, CPU_STA_IN => t_sta_in,
            CPU_SRV_OUT => t_srv_out, CPU_SRV_IN => t_srv_in, CPU_OPL_OUT => t_opl_out, CPU_OPL_IN => t_opl_in,
            CPU_HLD_OUT => t_hld_out, CPU_SEL_OUT => t_sel_out, CPU_SEL_IN => t_sel_in, CPU_SUP_OUT => t_sup_out,
            CPU_REQ_IN => t_req_in, CPU_MTR_OUT => t_mtr_out, CPU_MTR_IN => t_mtr_in, CPU_CLK_OUT => t_clk_out,
            CPU_BUS_OUT => t_bus_out, CPU_BUS_IN => t_bus_in);

    ------------------------------------------------------------------
    -- Channel model (Model 30 multiplexor, simplified)
    ------------------------------------------------------------------
    CPU: process
        variable st : std_logic_vector(7 downto 0);
        variable ok : boolean;
        variable last_status : std_logic_vector(7 downto 0);

        -- Initial selection; returns false if no device answered
        procedure select_dev(a, c : std_logic_vector(7 downto 0); found : out boolean) is
        begin
            bus_out <= to_bus(a);
            wait for 100 ns;
            adr_out <= '1';
            wait for 300 ns;
            sel_out <= '1';
            wait until adr_in = '1' or sel_in = '1' or sta_in = '1' for 20 us;
            if adr_in /= '1' then
                sel_out <= '0'; adr_out <= '0';
                found := false;
                wait for 200 ns;
                return;
            end if;
            sel_out <= '0';                       -- CPU drops Select Out on Address In
            assert opl_in = '1' report "OPL_IN not up with ADR_IN" severity error;
            assert from_bus(bus_in) = a and parity_ok(bus_in)
                report "wrong address/parity on Bus In: " & hex(from_bus(bus_in)) severity error;
            wait for 200 ns;
            adr_out <= '0';
            bus_out <= to_bus(c);
            wait for 100 ns;
            cmd_out <= '1';
            wait until adr_in = '0' for 20 us;
            assert adr_in = '0' report "ADR_IN did not drop on CMD_OUT" severity error;
            wait for 100 ns;
            cmd_out <= '0';
            found := true;
        end procedure;

        -- Service the connected device until it disconnects. stop_after: send
        -- Command Out (Stop) on the n-th Service In (-1 = never).
        -- out_data: bytes to send for an Output command.
        procedure serve(stop_after : integer; out_data : string; result : out std_logic_vector(7 downto 0)) is
            variable nsrv : integer := 0;
        begin
            result := x"FF";
            loop
                if not (sta_in = '1' or srv_in = '1' or opl_in = '0') then
                    wait until sta_in = '1' or srv_in = '1' or opl_in = '0' for 2 ms;
                end if;
                if opl_in = '0' and sta_in = '0' and srv_in = '0' then
                    exit;
                elsif sta_in = '1' then
                    wait for 50 ns;
                    assert parity_ok(bus_in) report "status parity" severity error;
                    result := from_bus(bus_in);
                    report "  status " & hex(from_bus(bus_in));
                    srv_out <= '1';
                    wait until sta_in = '0' for 20 us;
                    srv_out <= '0';
                    wait for 100 ns;
                elsif srv_in = '1' then
                    if nsrv = stop_after then
                        report "  Stop (Command Out) on Service In";
                        cmd_out <= '1';
                        wait until srv_in = '0' for 20 us;
                        cmd_out <= '0';
                    else
                        if out_data'length = 0 then  -- Input
                            wait for 50 ns;
                            assert parity_ok(bus_in) report "data parity" severity error;
                            in_bytes(n_in) := from_bus(bus_in);
                            n_in := n_in + 1;
                        else                         -- Output
                            bus_out <= to_bus(std_logic_vector(to_unsigned(character'pos(out_data(n_out + 1)), 8)));
                            n_out := n_out + 1;
                            wait for 50 ns;
                        end if;
                        srv_out <= '1';
                        wait until srv_in = '0' for 20 us;
                        srv_out <= '0';
                    end if;
                    nsrv := nsrv + 1;
                    wait for 100 ns;
                end if;
            end loop;
        end procedure;

        -- Poll: Select Out for a device with Request In up; Command Out = proceed
        procedure poll(found : out boolean) is
        begin
            if req_in /= '1' then wait until req_in = '1' for 2 ms; end if;
            if req_in /= '1' then found := false; return; end if;
            wait for 200 ns;
            sel_out <= '1';
            wait until adr_in = '1' or sel_in = '1' for 20 us;
            sel_out <= '0';
            if adr_in /= '1' then found := false; return; end if;
            assert from_bus(bus_in) = DEV report "poll: wrong address" severity error;
            wait for 100 ns;
            cmd_out <= '1';
            wait until adr_in = '0' for 20 us;
            wait for 100 ns;
            cmd_out <= '0';
            found := true;
        end procedure;

        -- Run a whole operation: select, then serve and poll until ending status
        procedure operation(c : std_logic_vector(7 downto 0); stop_after : integer; out_data : string;
                            final : out std_logic_vector(7 downto 0)) is
            variable f : boolean;
            variable s : std_logic_vector(7 downto 0);
        begin
            n_out := 0;
            select_dev(DEV, c, f);
            assert f report "device did not answer selection" severity failure;
            -- Initial status must not wait for the PS (the Model 30 gives up
            -- after about 200 us and raises Address Out)
            if sta_in /= '1' then wait until sta_in = '1' for 20 us; end if;
            assert sta_in = '1' report "no initial status within 20 us of Command Out" severity error;
            loop
                serve(stop_after, out_data, s);
                exit when s /= x"FF" and s /= x"00";   -- ending or other status
                poll(f);
                assert f report "device did not reconnect" severity failure;
            end loop;
            final := s;
        end procedure;
    begin
        wait for 1 us;
        opl_out <= '1';
        wait for 2 us;

        report "TEST 1: no device at address 0x99";
        select_dev(x"99", x"02", ok);
        assert not ok report "address 0x99 answered" severity error;

        report "TEST 2: Test I/O (command 00)";
        select_dev(DEV, x"00", ok);
        serve(-1, "", st);
        assert st = x"00" report "TIO status " & hex(st) severity error;

        report "TEST 3: Read (02) Input, Multiplex, 5 bytes";
        n_in := 0;
        operation(x"02", -1, "", st);
        assert st = x"0C" report "ending status " & hex(st) severity error;
        assert n_in = 5 report "received " & integer'image(n_in) & " bytes" severity error;
        assert in_bytes(0) = x"C8" and in_bytes(1) = x"C5" and in_bytes(4) = x"D6"
            report "wrong input data" severity error;

        report "TEST 4: Write (01) Output, Burst, Stop after 4 bytes";
        operation(x"01", 4, "ABCD", st);
        assert st = x"0C" report "ending status " & hex(st) severity error;

        report "TEST 5: Attention";
        poll(ok);
        assert ok report "no Request In for Attention" severity error;
        serve(-1, "", st);
        assert st = x"80" report "attention status " & hex(st) severity error;

        report "TEST 6: Busy while a Multiplex transfer is active";
        select_dev(DEV, x"02", ok);
        serve(-1, "", st);              -- initial status 00, device disconnects
        assert st = x"00" report "initial status " & hex(st) severity error;
        select_dev(DEV, x"04", ok);     -- second command while busy
        serve(-1, "", st);
        assert st = x"10" report "busy status " & hex(st) severity error;
        n_in := 0;
        loop                            -- finish the first transfer
            poll(ok);
            exit when not ok;
            serve(-1, "", st);
            exit when st = x"0C";
        end loop;
        assert st = x"0C" and n_in = 3 report "busy test end " & hex(st) & " n=" & integer'image(n_in) severity error;

        report "TEST 7: Read (02), GO 300 us after the command";
        n_in := 0;
        operation(x"02", -1, "", st);
        assert st = x"0C" report "ending status " & hex(st) severity error;
        assert n_in = 2 and in_bytes(0) = x"C1" and in_bytes(1) = x"C2"
            report "slow GO: received " & integer'image(n_in) & " bytes" severity error;

        report "TEST 8: command rejected (LENGTH 0, Unit Check)";
        operation(x"07", -1, "", st);
        assert st = x"0E" report "reject ending status " & hex(st) severity error;

        report "TEST 9: next command before the PS has read the last result";
        operation(x"01", -1, "XYZ", st);
        assert st = x"0C" report "ending status " & hex(st) severity error;
        select_dev(DEV, x"03", ok);
        serve(-1, "", st);
        assert st = x"00" report "initial status " & hex(st) severity error;
        cpu_step <= 9;
        loop
            poll(ok);
            assert ok report "no reconnection for the ending status" severity failure;
            serve(-1, "", st);
            exit when st /= x"00" and st /= x"FF";
        end loop;
        assert st = x"0C" report "no-op ending status " & hex(st) severity error;

        report "TEST 10: Interface Disconnect during initial status";
        select_dev(DEV, x"02", ok);
        if sta_in /= '1' then wait until sta_in = '1' for 20 us; end if;
        assert sta_in = '1' report "no initial status" severity error;
        bus_out <= to_bus(x"FF");
        wait for 100 ns;
        adr_out <= '1';                     -- Address Out instead of Service Out
        wait until opl_in = '0' for 5 us;
        assert opl_in = '0' and sta_in = '0' report "device did not disconnect" severity error;
        wait for 200 ns;
        adr_out <= '0';
        cpu_step <= 10;
        wait for 100 us;
        assert req_in = '0' report "Request In for a dropped command" severity error;
        select_dev(DEV, x"00", ok);         -- Test I/O: nothing pending, not busy
        serve(-1, "", st);
        assert st = x"00" report "TIO after disconnect " & hex(st) severity error;
        cpu_step <= 11;

        wait for 5 us;
        report "CPU model done";
        wait;
    end process;

    ------------------------------------------------------------------
    -- Processor System model (AXI)
    ------------------------------------------------------------------
    PS: process
        procedure wr(a : integer; d : std_logic_vector(31 downto 0)) is
        begin
            wait until rising_edge(clk);
            awaddr <= std_logic_vector(to_unsigned(a, 14)); wdata <= d;
            awvalid <= '1'; wvalid <= '1'; bready <= '1';
            loop
                wait until rising_edge(clk);
                if awready = '1' then awvalid <= '0'; wvalid <= '0'; end if;
                exit when bvalid = '1';
            end loop;
            awvalid <= '0'; wvalid <= '0'; bready <= '0';
        end procedure;
        procedure rd(a : integer; d : out std_logic_vector(31 downto 0)) is
        begin
            wait until rising_edge(clk);
            araddr <= std_logic_vector(to_unsigned(a, 14));
            arvalid <= '1'; rready <= '1';
            loop
                wait until rising_edge(clk);
                if arready = '1' then arvalid <= '0'; end if;
                exit when rvalid = '1';
            end loop;
            d := rdata;
            arvalid <= '0'; rready <= '0';
        end procedure;
        variable d : std_logic_vector(31 downto 0);
        -- wait for a command and check it
        procedure get_cmd(expect : std_logic_vector(7 downto 0)) is
        begin
            if irq /= '1' then wait until irq = '1' for 2 ms; end if;
            rd(16#0C#, d);
            assert d(8) = '1' report "PS: no CMD_PENDING" severity error;
            assert d(7 downto 0) = expect report "PS: command " & hex(d(7 downto 0)) severity error;
            report "  PS: command " & hex(d(7 downto 0));
        end procedure;
    begin
        wait for 200 ns;
        aresetn <= '1';
        wait for 100 ns;
        wr(16#10#, x"00000002");          -- BYTETIME 2 us
        rd(16#10#, d);
        assert d = x"00000002" report "BYTETIME" severity error;
        rd(16#00#, d);
        report "  PS: CONFIG " & hex(d);

        -- TEST 3: Read, input "HELLO" in EBCDIC (C8 C5 D3 D3 D6), multiplex
        get_cmd(x"02");
        wr(16#2000#, x"D3D3C5C8");
        wr(16#2004#, x"000000D6");
        wr(16#14#, x"00000005");          -- LENGTH 5
        wr(16#08#, x"00000003");          -- GO | INPUT, multiplex
        wait for 1 us;                    -- let CMD_PENDING (irq) drop

        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and unsigned(d(29 downto 16)) = 5 report "PS: test 3 STATUS " & hex(d) severity error;
        wr(16#08#, x"00000010");          -- CLEAR
        wait for 1 us;                    -- let DONE (irq) drop

        -- TEST 4: Write, output, burst, LENGTH 10 (channel stops after 4)
        get_cmd(x"01");
        wr(16#14#, x"0000000A");
        wr(16#08#, x"00000005");          -- GO | BURST, output
        wait for 1 us;                    -- let CMD_PENDING (irq) drop

        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and d(11) = '1' and unsigned(d(29 downto 16)) = 4
            report "PS: test 4 STATUS " & hex(d) severity error;
        rd(16#2000#, d);
        assert d = x"44434241" report "PS: output data " & hex(d) severity error;
        report "  PS: received " & hex(d);
        wr(16#08#, x"00000010");          -- CLEAR
        wait for 1 us;                    -- let DONE (irq) drop

        -- TEST 5: Attention
        wr(16#08#, x"00000008");
        wait for 30 us;
        rd(16#0C#, d);
        assert d(12) = '0' report "PS: attention still pending" severity error;

        -- TEST 6: Read 3 bytes, multiplex (a second command gets Busy)
        get_cmd(x"02");
        wr(16#14#, x"00000003");
        wr(16#08#, x"00000003");
        wait for 1 us;                    -- let CMD_PENDING (irq) drop
        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and unsigned(d(29 downto 16)) = 3 report "PS: test 6 STATUS " & hex(d) severity error;
        wr(16#08#, x"00000010");          -- CLEAR
        wait for 1 us;

        -- TEST 7: Read 2 bytes, GO 300 us after the command
        get_cmd(x"02");
        wait for 300 us;
        rd(16#18#, d);
        assert d(3 downto 0) = x"0" and d(8) = '0'
            report "PS: test 7 not disconnected while waiting for GO, STATE " & hex(d) severity error;
        wr(16#2000#, x"0000C2C1");
        wr(16#14#, x"00000002");
        wr(16#08#, x"00000003");          -- GO | INPUT, multiplex
        wait for 1 us;
        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and unsigned(d(29 downto 16)) = 2 report "PS: test 7 STATUS " & hex(d) severity error;
        wr(16#08#, x"00000010");
        wait for 1 us;

        -- TEST 8: reject: LENGTH 0, extra status Unit Check
        get_cmd(x"07");
        wr(16#14#, x"00000000");
        wr(16#08#, x"00000201");          -- GO, status 02
        wait for 1 us;
        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and unsigned(d(29 downto 16)) = 0 report "PS: test 8 STATUS " & hex(d) severity error;
        wr(16#08#, x"00000010");
        wait for 1 us;

        -- TEST 9: Write 3 bytes; read the result only after command 03 has come
        get_cmd(x"01");
        wr(16#14#, x"00000003");
        wr(16#08#, x"00000001");          -- GO, output, multiplex
        if cpu_step < 9 then wait until cpu_step = 9 for 5 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and d(8) = '1' and d(7 downto 0) = x"03" and unsigned(d(29 downto 16)) = 3
            report "PS: test 9 result lost, STATUS " & hex(d) severity error;
        rd(16#2000#, d);
        assert d(23 downto 0) = x"5A5958" report "PS: test 9 data " & hex(d) severity error;
        wr(16#08#, x"00000010");          -- CLEAR (as S360_WAIT_END does)
        wr(16#14#, x"00000000");
        wr(16#08#, x"00000001");          -- GO for 03 with LENGTH 0
        wait for 1 us;
        if irq /= '1' then wait until irq = '1' for 2 ms; end if;
        rd(16#0C#, d);
        assert d(10) = '1' and d(8) = '0' and unsigned(d(29 downto 16)) = 0
            report "PS: test 9 no-op STATUS " & hex(d) severity error;
        wr(16#08#, x"00000010");
        wait for 1 us;

        -- TEST 10: the command dropped by Interface Disconnect
        if cpu_step < 10 then wait until cpu_step = 10 for 5 ms; end if;
        rd(16#0C#, d);
        assert d(8) = '0' and d(15) = '1' report "PS: test 10 STATUS " & hex(d) severity error;
        if cpu_step < 11 then wait until cpu_step = 11 for 5 ms; end if;
        assert cpu_step = 11 report "PS: CPU model did not finish" severity error;

        wait for 20 us;
        report "SIMULATION COMPLETE";
        done_sim <= true;
        wait;
    end process;
end sim;
