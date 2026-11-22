----------------------------------------------------------------------------------
-- Module Name: channel_scope - Behavioral
-- Description: Logic analyser for the S/360 multiplexor channel. It sits in the
--              channel chain like a channel_peripheral (CPU port towards the
--              CPU, CHAN port towards the next device), passes every signal
--              straight through, and records the bus and tags in block RAM
--              each time any of them changes. The Processor System sets the
--              trigger, arms the capture and reads the samples over AXI
--              (chscope on Linux writes them out as a VCD file for GTKWave).
--
-- Placed next to the CPU it sees the whole channel: the out-tags and Bus Out
-- from the CPU, and the in-tags and Bus In from all devices together.
--
-- Sampling: the channel signals come from the CPU clock domain and are
-- synchronised to s_axi_aclk (two flip-flops). A sample is then taken only
-- when it has been the same for two clocks, so a Bus Out value caught while
-- its bits are changing is not recorded (CONTROL.NOFILTER turns this off).
-- An entry is stored for the first sample after ARM, for every change, for
-- the trigger, and when the time since the last entry reaches its maximum
-- (2^22-1 clocks, 84 ms at 50 MHz) so that long gaps keep their length.
--
-- Trigger: the sample matches when (sample and MASK) = (VALUE and MASK) in
-- both sample words. With CONTROL.EDGE = 0 the trigger is the first match
-- after ARM (all-zero masks trigger at once); with EDGE = 1 it is the first
-- change from no match to match. CONTROL.FORCE triggers at once. After the
-- trigger the scope stores POSTTRIG entries (the trigger entry included) and
-- stops; the rest of the ring buffer holds what came before the trigger.
--
-- Sample entry (64 bits: word 0 at +0, word 1 at +4)
-- ---------------------------------------------------
-- Byte values have IBM bit 0 as the most significant bit (0x80), as on the
-- console; parity is the bus parity line as seen (odd parity when correct).
--
--   Word 0  [7:0]   Bus Out byte          [8]  Bus Out parity
--           [9]  ADR_OUT  [10] CMD_OUT  [11] SRV_OUT  [12] OPL_OUT  [13] HLD_OUT
--           [14] SEL_OUT  [15] SUP_OUT  [16] MTR_OUT  [17] CLK_OUT
--           [18] ADR_IN   [19] STA_IN   [20] SRV_IN   [21] OPL_IN   [22] SEL_IN
--           [23] REQ_IN   [24] MTR_IN   [31:25] 0
--   Word 1  [7:0]   Bus In byte           [8]  Bus In parity
--           [9]     TRIGGER: this is the trigger entry
--           [31:10] DELTA: s_axi_aclk cycles since the previous entry
--                   (0 for the first entry after ARM)
--
-- Register Map (AXI4-Lite slave S_AXI, 32-bit, 128K address space)
-- ----------------------------------------------------------------
-- All registers are 32 bits. Every access gets an OKAY response.
-- Unused offsets read as 0 and ignore writes.
--
--   Offset           Name      Access  Contents
--   0x00000          CONFIG    RO      [15:0]  DEPTH (entries in the buffer)
--                                      [23:16] CLK_FREQ_MHZ (s_axi_aclk, for DELTA)
--                                      [31:24] Version, 1
--   0x00004          CONTROL   RW      [0]  ARM (write 1, reads 0): clear the buffer
--                                           and start capturing; clears DONE
--                                      [1]  STOP (write 1, reads 0): stop capturing
--                                           now and set DONE
--                                      [2]  FORCE (write 1, reads 0): trigger now
--                                      [8]  EDGE: trigger on a change to a match
--                                      [9]  IRQ_EN: irq when DONE is set
--                                      [10] NOFILTER: record unsettled samples too
--                                      Byte writes supported. Reset value 0.
--   0x00008          STATUS    RO      [0]  RUNNING: capturing
--                                      [1]  TRIGGERED
--                                      [2]  DONE: capture finished (irq if IRQ_EN)
--                                      [3]  WRAPPED: the buffer has filled at
--                                           least once
--                                      [31:16] ENTRIES: valid entries, 0-DEPTH
--   0x0000C          POSTTRIG  RW      [15:0] Entries to store from the trigger on,
--                                      1-DEPTH (0 counts as 1, larger values as
--                                      DEPTH). Reset value DEPTH/2.
--   0x00010          WRPTR     RO      Index of the next entry to be written. Once
--                                      WRAPPED, this is also the oldest entry.
--   0x00014          TRIGPTR   RO      Index of the trigger entry (when TRIGGERED)
--   0x00018          MASK0     RW      Trigger mask for word 0
--   0x0001C          VALUE0    RW      Trigger value for word 0
--   0x00020          MASK1     RW      [8:0] Trigger mask for word 1 (Bus In)
--   0x00024          VALUE1    RW      [8:0] Trigger value for word 1
--   0x00028          LIVE0     RO      Current sample, word 0 layout
--   0x0002C          LIVE1     RO      Current sample, word 1 layout ([31:9] 0)
--   0x00030-0x0FFFF  -         -       Reserved, read as 0
--   0x10000-0x1FFFF  BUFFER    RO      Entry n at 0x10000 + 8n, n = 0 to DEPTH-1.
--                                      Offsets beyond DEPTH read as 0.
--
-- Reading a capture: when STATUS.DONE is set, the entries in time order are
-- WRPTR, WRPTR+1 ... DEPTH-1, 0 ... WRPTR-1 if WRAPPED, otherwise 0 ... WRPTR-1.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity channel_scope is
    Generic (
           -- Entries in the sample buffer: a power of two, 16-8192
           -- (64 bits each: 4096 entries use 6 RAMB36 and 1 RAMB18)
           DEPTH : integer range 16 to 8192 := 4096;
           -- s_axi_aclk frequency in MHz, reported in CONFIG for the time scale
           CLK_FREQ_MHZ : integer range 1 to 250 := 50);
    Port ( CPU_ADR_OUT : in STD_LOGIC;
           CPU_ADR_IN : out STD_LOGIC;
           CPU_CMD_OUT : in STD_LOGIC;
           CPU_STA_IN : out STD_LOGIC;
           CPU_SRV_OUT : in STD_LOGIC;
           CPU_SRV_IN : out STD_LOGIC;
           CPU_OPL_OUT : in STD_LOGIC;
           CPU_OPL_IN : out STD_LOGIC;
           CPU_HLD_OUT : in STD_LOGIC;
           CPU_SEL_OUT : in STD_LOGIC;
           CPU_SEL_IN : out STD_LOGIC;
           CPU_SUP_OUT : in STD_LOGIC;
           CPU_REQ_IN : out STD_LOGIC;
           CPU_MTR_OUT : in STD_LOGIC;
           CPU_MTR_IN : out STD_LOGIC;
           CPU_CLK_OUT : in STD_LOGIC;
           CPU_BUS_OUT : in STD_LOGIC_VECTOR (8 downto 0);
           CPU_BUS_IN : out STD_LOGIC_VECTOR (8 downto 0);

           CHAN_ADR_OUT : out STD_LOGIC;
           CHAN_ADR_IN : in STD_LOGIC;
           CHAN_CMD_OUT : out STD_LOGIC;
           CHAN_STA_IN : in STD_LOGIC;
           CHAN_SRV_OUT : out STD_LOGIC;
           CHAN_SRV_IN : in STD_LOGIC;
           CHAN_OPL_OUT : out STD_LOGIC;
           CHAN_OPL_IN : in STD_LOGIC;
           CHAN_HLD_OUT : out STD_LOGIC;
           CHAN_SEL_OUT : out STD_LOGIC;
           CHAN_SEL_IN : in STD_LOGIC;
           CHAN_SUP_OUT : out STD_LOGIC;
           CHAN_REQ_IN : in STD_LOGIC;
           CHAN_MTR_OUT : out STD_LOGIC;
           CHAN_MTR_IN : in STD_LOGIC;
           CHAN_CLK_OUT : out STD_LOGIC;
           CHAN_BUS_OUT : out STD_LOGIC_VECTOR (8 downto 0);
           CHAN_BUS_IN : in STD_LOGIC_VECTOR (8 downto 0);

           -- AXI4-Lite slave (S_AXI), see the Register Map at the top of the file
           s_axi_aclk : in STD_LOGIC;
           s_axi_aresetn : in STD_LOGIC;
           s_axi_awaddr : in STD_LOGIC_VECTOR (16 downto 0);
           s_axi_awprot : in STD_LOGIC_VECTOR (2 downto 0);
           s_axi_awvalid : in STD_LOGIC;
           s_axi_awready : out STD_LOGIC;
           s_axi_wdata : in STD_LOGIC_VECTOR (31 downto 0);
           s_axi_wstrb : in STD_LOGIC_VECTOR (3 downto 0);
           s_axi_wvalid : in STD_LOGIC;
           s_axi_wready : out STD_LOGIC;
           s_axi_bresp : out STD_LOGIC_VECTOR (1 downto 0);
           s_axi_bvalid : out STD_LOGIC;
           s_axi_bready : in STD_LOGIC;
           s_axi_araddr : in STD_LOGIC_VECTOR (16 downto 0);
           s_axi_arprot : in STD_LOGIC_VECTOR (2 downto 0);
           s_axi_arvalid : in STD_LOGIC;
           s_axi_arready : out STD_LOGIC;
           s_axi_rdata : out STD_LOGIC_VECTOR (31 downto 0);
           s_axi_rresp : out STD_LOGIC_VECTOR (1 downto 0);
           s_axi_rvalid : out STD_LOGIC;
           s_axi_rready : in STD_LOGIC;

           -- Interrupt to the Processor System: capture done (STATUS.DONE and
           -- CONTROL.IRQ_EN). Level, active high. May be left unconnected.
           irq : out STD_LOGIC);
end channel_scope;

architecture Behavioral of channel_scope is

attribute X_INTERFACE_INFO : string;
attribute X_INTERFACE_MODE : string;
attribute X_INTERFACE_PARAMETER : string;

attribute X_INTERFACE_MODE of CPU_ADR_OUT : signal is "slave"; -- From CPU
attribute X_INTERFACE_INFO of CPU_ADR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU ADR_OUT";
attribute X_INTERFACE_INFO of CPU_ADR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU ADR_IN";
attribute X_INTERFACE_INFO of CPU_CMD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU CMD_OUT";
attribute X_INTERFACE_INFO of CPU_STA_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU STA_IN";
attribute X_INTERFACE_INFO of CPU_SRV_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU SRV_OUT";
attribute X_INTERFACE_INFO of CPU_SRV_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU SRV_IN";
attribute X_INTERFACE_INFO of CPU_OPL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU OPL_OUT";
attribute X_INTERFACE_INFO of CPU_OPL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU OPL_IN";
attribute X_INTERFACE_INFO of CPU_HLD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU HLD_OUT";
attribute X_INTERFACE_INFO of CPU_SEL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU SEL_OUT";
attribute X_INTERFACE_INFO of CPU_SEL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU SEL_IN";
attribute X_INTERFACE_INFO of CPU_SUP_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU SUP_OUT";
attribute X_INTERFACE_INFO of CPU_REQ_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU REQ_IN";
attribute X_INTERFACE_INFO of CPU_MTR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU MTR_OUT";
attribute X_INTERFACE_INFO of CPU_MTR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU MTR_IN";
attribute X_INTERFACE_INFO of CPU_CLK_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU CLK_OUT";
attribute X_INTERFACE_INFO of CPU_BUS_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU BUS_OUT";
attribute X_INTERFACE_INFO of CPU_BUS_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CPU BUS_IN";

attribute X_INTERFACE_MODE of CHAN_ADR_OUT : signal is "master"; -- To the next device
attribute X_INTERFACE_INFO of CHAN_ADR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN ADR_OUT";
attribute X_INTERFACE_INFO of CHAN_ADR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN ADR_IN";
attribute X_INTERFACE_INFO of CHAN_CMD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN CMD_OUT";
attribute X_INTERFACE_INFO of CHAN_STA_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN STA_IN";
attribute X_INTERFACE_INFO of CHAN_SRV_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN SRV_OUT";
attribute X_INTERFACE_INFO of CHAN_SRV_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN SRV_IN";
attribute X_INTERFACE_INFO of CHAN_OPL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN OPL_OUT";
attribute X_INTERFACE_INFO of CHAN_OPL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN OPL_IN";
attribute X_INTERFACE_INFO of CHAN_HLD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN HLD_OUT";
attribute X_INTERFACE_INFO of CHAN_SEL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN SEL_OUT";
attribute X_INTERFACE_INFO of CHAN_SEL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN SEL_IN";
attribute X_INTERFACE_INFO of CHAN_SUP_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN SUP_OUT";
attribute X_INTERFACE_INFO of CHAN_REQ_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN REQ_IN";
attribute X_INTERFACE_INFO of CHAN_MTR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN MTR_OUT";
attribute X_INTERFACE_INFO of CHAN_MTR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN MTR_IN";
attribute X_INTERFACE_INFO of CHAN_CLK_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN CLK_OUT";
attribute X_INTERFACE_INFO of CHAN_BUS_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN BUS_OUT";
attribute X_INTERFACE_INFO of CHAN_BUS_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 CHAN BUS_IN";

attribute X_INTERFACE_INFO of s_axi_aclk : signal is "xilinx.com:signal:clock:1.0 s_axi_aclk CLK";
attribute X_INTERFACE_PARAMETER of s_axi_aclk : signal is "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn";
attribute X_INTERFACE_INFO of s_axi_aresetn : signal is "xilinx.com:signal:reset:1.0 s_axi_aresetn RST";
attribute X_INTERFACE_PARAMETER of s_axi_aresetn : signal is "POLARITY ACTIVE_LOW";
attribute X_INTERFACE_PARAMETER of s_axi_awaddr : signal is "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 17";
attribute X_INTERFACE_INFO of s_axi_awaddr : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWADDR";
attribute X_INTERFACE_INFO of s_axi_awprot : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWPROT";
attribute X_INTERFACE_INFO of s_axi_awvalid : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWVALID";
attribute X_INTERFACE_INFO of s_axi_awready : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWREADY";
attribute X_INTERFACE_INFO of s_axi_wdata : signal is "xilinx.com:interface:aximm:1.0 S_AXI WDATA";
attribute X_INTERFACE_INFO of s_axi_wstrb : signal is "xilinx.com:interface:aximm:1.0 S_AXI WSTRB";
attribute X_INTERFACE_INFO of s_axi_wvalid : signal is "xilinx.com:interface:aximm:1.0 S_AXI WVALID";
attribute X_INTERFACE_INFO of s_axi_wready : signal is "xilinx.com:interface:aximm:1.0 S_AXI WREADY";
attribute X_INTERFACE_INFO of s_axi_bresp : signal is "xilinx.com:interface:aximm:1.0 S_AXI BRESP";
attribute X_INTERFACE_INFO of s_axi_bvalid : signal is "xilinx.com:interface:aximm:1.0 S_AXI BVALID";
attribute X_INTERFACE_INFO of s_axi_bready : signal is "xilinx.com:interface:aximm:1.0 S_AXI BREADY";
attribute X_INTERFACE_INFO of s_axi_araddr : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARADDR";
attribute X_INTERFACE_INFO of s_axi_arprot : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARPROT";
attribute X_INTERFACE_INFO of s_axi_arvalid : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARVALID";
attribute X_INTERFACE_INFO of s_axi_arready : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARREADY";
attribute X_INTERFACE_INFO of s_axi_rdata : signal is "xilinx.com:interface:aximm:1.0 S_AXI RDATA";
attribute X_INTERFACE_INFO of s_axi_rresp : signal is "xilinx.com:interface:aximm:1.0 S_AXI RRESP";
attribute X_INTERFACE_INFO of s_axi_rvalid : signal is "xilinx.com:interface:aximm:1.0 S_AXI RVALID";
attribute X_INTERFACE_INFO of s_axi_rready : signal is "xilinx.com:interface:aximm:1.0 S_AXI RREADY";
attribute X_INTERFACE_INFO of irq : signal is "xilinx.com:signal:interrupt:1.0 irq INTERRUPT";
attribute X_INTERFACE_PARAMETER of irq : signal is "SENSITIVITY LEVEL_HIGH";

function clog2(n : integer) return integer is
    variable r : integer := 0;
begin
    while 2**r < n loop
        r := r + 1;
    end loop;
    return r;
end function;
constant ABITS : integer := clog2(DEPTH);

-- Sample buffer: simple dual-port block RAM, written by the capture logic and
-- read by AXI. Bits 31:0 are word 0, bits 63:32 word 1.
type ram_type is array (0 to DEPTH - 1) of std_logic_vector(63 downto 0);
signal ram : ram_type;
signal ram_q : std_logic_vector(63 downto 0) := (others => '0');

-- Channel signals, synchronised to s_axi_aclk. Raw sample order:
-- [8:0] Bus Out, [17:9] out-tags, [26:18] Bus In, [33:27] in-tags
constant RAW_BITS : integer := 34;
signal raw : std_logic_vector(RAW_BITS - 1 downto 0);
signal sync1, sync2, sync3 : std_logic_vector(RAW_BITS - 1 downto 0) := (others => '0');
attribute ASYNC_REG : string;
attribute ASYNC_REG of sync1 : signal is "TRUE";
attribute ASYNC_REG of sync2 : signal is "TRUE";
signal smp, smp_prev : std_logic_vector(RAW_BITS - 1 downto 0) := (others => '0');
signal w0, w1 : std_logic_vector(31 downto 0);   -- smp in the entry layout (DELTA, TRIGGER 0)

-- Registers
signal control_reg : std_logic_vector(31 downto 0) := (others => '0');
signal arm_pulse, stop_pulse, force_pulse : std_logic := '0';
signal edge_mode, irq_en, nofilter : std_logic;
constant POSTTRIG_DEFAULT : unsigned(15 downto 0) := to_unsigned(DEPTH / 2, 16);
signal posttrig_reg : unsigned(15 downto 0) := POSTTRIG_DEFAULT;
signal posttrig : unsigned(15 downto 0);        -- limited to 1-DEPTH
signal mask0, value0 : std_logic_vector(31 downto 0) := (others => '0');
signal mask1, value1 : std_logic_vector(8 downto 0) := (others => '0');

-- Capture state
constant DELTA_MAX : unsigned(21 downto 0) := (others => '1');
signal running, triggered, done, wrapped, first : std_logic := '0';
signal wrptr, trigptr : unsigned(ABITS - 1 downto 0) := (others => '0');
signal entries : unsigned(15 downto 0) := (others => '0');
signal remaining : unsigned(15 downto 0) := (others => '0');
signal delta : unsigned(21 downto 0) := (others => '0');
signal match, match_prev, hit, do_trig, store : std_logic;
signal entry : std_logic_vector(63 downto 0);

-- AXI4-Lite handshake state
signal aw_ready, b_valid : std_logic := '0';
signal ar_ready, r_valid, rd_pending : std_logic := '0';
signal rd_addr : std_logic_vector(16 downto 0) := (others => '0');
signal r_data : std_logic_vector(31 downto 0) := (others => '0');
signal wr_en, rd_en : std_logic;

-- Channel bus to byte: bus bit i is IBM bit i (bit 0 most significant)
function bus_to_byte(b : std_logic_vector(8 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(7 downto 0);
begin
    for i in 0 to 7 loop
        r(7 - i) := b(i);
    end loop;
    return r;
end function;

begin

assert 2**ABITS = DEPTH report "channel_scope: DEPTH must be a power of two" severity failure;

-- Pass-through: the scope only watches
CHAN_ADR_OUT <= CPU_ADR_OUT;
CHAN_CMD_OUT <= CPU_CMD_OUT;
CHAN_SRV_OUT <= CPU_SRV_OUT;
CHAN_OPL_OUT <= CPU_OPL_OUT;
CHAN_HLD_OUT <= CPU_HLD_OUT;
CHAN_SEL_OUT <= CPU_SEL_OUT;
CHAN_SUP_OUT <= CPU_SUP_OUT;
CHAN_MTR_OUT <= CPU_MTR_OUT;
CHAN_CLK_OUT <= CPU_CLK_OUT;
CHAN_BUS_OUT <= CPU_BUS_OUT;

CPU_ADR_IN <= CHAN_ADR_IN;
CPU_STA_IN <= CHAN_STA_IN;
CPU_SRV_IN <= CHAN_SRV_IN;
CPU_OPL_IN <= CHAN_OPL_IN;
CPU_SEL_IN <= CHAN_SEL_IN;
CPU_REQ_IN <= CHAN_REQ_IN;
CPU_MTR_IN <= CHAN_MTR_IN;
CPU_BUS_IN <= CHAN_BUS_IN;

-- Sampling ------------------------------------------------------------------

raw <= CHAN_MTR_IN & CHAN_REQ_IN & CHAN_SEL_IN & CHAN_OPL_IN & CHAN_SRV_IN & CHAN_STA_IN & CHAN_ADR_IN
     & CHAN_BUS_IN
     & CPU_CLK_OUT & CPU_MTR_OUT & CPU_SUP_OUT & CPU_SEL_OUT & CPU_HLD_OUT
     & CPU_OPL_OUT & CPU_SRV_OUT & CPU_CMD_OUT & CPU_ADR_OUT
     & CPU_BUS_OUT;

SAMPLE: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        sync1 <= raw;
        sync2 <= sync1;
        sync3 <= sync2;
        -- Take the sample once it has settled for two clocks
        if nofilter = '1' or sync2 = sync3 then
            smp <= sync2;
        end if;
        smp_prev <= smp;
        match_prev <= match;
    end if;
end process;

w0 <= "0000000" & smp(33 downto 27) & smp(17 downto 9) & smp(8) & bus_to_byte(smp(8 downto 0));
w1 <= (31 downto 9 => '0') & smp(26) & bus_to_byte(smp(26 downto 18));

-- Trigger and store decisions
match <= '1' when ((w0 xor value0) and mask0) = x"00000000"
              and ((w1(8 downto 0) xor value1) and mask1) = "000000000" else '0';
hit <= force_pulse or (match and (not edge_mode or not match_prev));
do_trig <= running and not triggered and hit;
store <= '1' when running = '1' and (first = '1' or do_trig = '1' or smp /= smp_prev or delta = DELTA_MAX)
    else '0';

entry <= std_logic_vector(delta) & do_trig & w1(8 downto 0) & w0;

posttrig <= to_unsigned(1, 16) when posttrig_reg = 0
       else to_unsigned(DEPTH, 16) when posttrig_reg > DEPTH
       else posttrig_reg;

CAPTURE: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        if s_axi_aresetn = '0' then
            running <= '0';
            triggered <= '0';
            done <= '0';
            wrapped <= '0';
            first <= '0';
            wrptr <= (others => '0');
            trigptr <= (others => '0');
            entries <= (others => '0');
            delta <= (others => '0');
        elsif arm_pulse = '1' then
            running <= '1';
            triggered <= '0';
            done <= '0';
            wrapped <= '0';
            first <= '1';
            wrptr <= (others => '0');
            trigptr <= (others => '0');
            entries <= (others => '0');
            delta <= (others => '0');
        elsif stop_pulse = '1' then
            if running = '1' then
                running <= '0';
                done <= '1';
            end if;
        elsif running = '1' then
            first <= '0';
            if store = '1' then
                wrptr <= wrptr + 1;
                if wrptr = DEPTH - 1 then
                    wrapped <= '1';
                end if;
                if entries /= DEPTH then
                    entries <= entries + 1;
                end if;
                delta <= to_unsigned(1, delta'length);
                if do_trig = '1' then
                    triggered <= '1';
                    trigptr <= wrptr;
                    remaining <= posttrig - 1;
                    if posttrig = 1 then
                        running <= '0';
                        done <= '1';
                    end if;
                elsif triggered = '1' then
                    remaining <= remaining - 1;
                    if remaining = 1 then
                        running <= '0';
                        done <= '1';
                    end if;
                end if;
            else
                delta <= delta + 1;
            end if;
        end if;
    end if;
end process;

RAM_WRITE: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        if store = '1' then
            ram(to_integer(wrptr)) <= entry;
        end if;
    end if;
end process;

irq <= done and irq_en;

-- AXI4-Lite slave ------------------------------------------------------------

edge_mode <= control_reg(8);
irq_en <= control_reg(9);
nofilter <= control_reg(10);

wr_en <= s_axi_awvalid and s_axi_wvalid and not aw_ready and not b_valid;
rd_en <= s_axi_arvalid and not ar_ready and not rd_pending and not r_valid;

s_axi_awready <= aw_ready;
s_axi_wready <= aw_ready;
s_axi_bvalid <= b_valid;
s_axi_bresp <= "00"; -- OKAY
s_axi_arready <= ar_ready;
s_axi_rvalid <= r_valid;
s_axi_rdata <= r_data;
s_axi_rresp <= "00"; -- OKAY

RAM_READ: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        if rd_en = '1' then
            ram_q <= ram(to_integer(unsigned(s_axi_araddr(ABITS + 2 downto 3))));
        end if;
    end if;
end process;

AXI_HANDSHAKE: process (s_axi_aclk)
    -- Merge the written bytes into a register value
    function merge(old, d, strb : std_logic_vector) return std_logic_vector is
        variable r : std_logic_vector(31 downto 0) := old;
    begin
        for b in 0 to 3 loop
            if strb(b) = '1' then
                r(8*b+7 downto 8*b) := d(8*b+7 downto 8*b);
            end if;
        end loop;
        return r;
    end function;
    variable v : std_logic_vector(31 downto 0);
begin
    if rising_edge(s_axi_aclk) then
        if s_axi_aresetn = '0' then
            aw_ready <= '0';
            b_valid <= '0';
            ar_ready <= '0';
            r_valid <= '0';
            rd_pending <= '0';
            control_reg <= (others => '0');
            posttrig_reg <= POSTTRIG_DEFAULT;
            mask0 <= (others => '0');
            value0 <= (others => '0');
            mask1 <= (others => '0');
            value1 <= (others => '0');
            arm_pulse <= '0';
            stop_pulse <= '0';
            force_pulse <= '0';
        else
            arm_pulse <= '0';
            stop_pulse <= '0';
            force_pulse <= '0';
            -- Write channel
            aw_ready <= wr_en;
            if wr_en = '1' then
                b_valid <= '1';
                if s_axi_awaddr(16 downto 6) = "00000000000" then
                    case s_axi_awaddr(5 downto 2) is
                        when "0001" => -- CONTROL
                            v := merge(control_reg, s_axi_wdata, s_axi_wstrb);
                            if s_axi_wstrb(0) = '1' then
                                -- Action bits are pulses and are not stored
                                arm_pulse <= s_axi_wdata(0);
                                stop_pulse <= s_axi_wdata(1);
                                force_pulse <= s_axi_wdata(2);
                            end if;
                            v(2 downto 0) := "000";
                            control_reg <= v;
                        when "0011" => -- POSTTRIG
                            v := merge(x"0000" & std_logic_vector(posttrig_reg), s_axi_wdata, s_axi_wstrb);
                            posttrig_reg <= unsigned(v(15 downto 0));
                        when "0110" => -- MASK0
                            mask0 <= merge(mask0, s_axi_wdata, s_axi_wstrb);
                        when "0111" => -- VALUE0
                            value0 <= merge(value0, s_axi_wdata, s_axi_wstrb);
                        when "1000" => -- MASK1
                            v := merge("00000000000000000000000" & mask1, s_axi_wdata, s_axi_wstrb);
                            mask1 <= v(8 downto 0);
                        when "1001" => -- VALUE1
                            v := merge("00000000000000000000000" & value1, s_axi_wdata, s_axi_wstrb);
                            value1 <= v(8 downto 0);
                        when others =>
                            null;
                    end case;
                end if;
            elsif b_valid = '1' and s_axi_bready = '1' then
                b_valid <= '0';
            end if;

            -- Read channel: one cycle for the buffer RAM before RVALID
            ar_ready <= rd_en;
            if rd_en = '1' then
                rd_addr <= s_axi_araddr;
                rd_pending <= '1';
            elsif rd_pending = '1' then
                rd_pending <= '0';
                r_valid <= '1';
                r_data <= (others => '0');
                if rd_addr(16) = '1' then
                    if unsigned(rd_addr(15 downto 3)) < DEPTH then
                        if rd_addr(2) = '0' then
                            r_data <= ram_q(31 downto 0);
                        else
                            r_data <= ram_q(63 downto 32);
                        end if;
                    end if;
                elsif rd_addr(15 downto 6) = "0000000000" then
                    case rd_addr(5 downto 2) is
                        when "0000" => -- CONFIG
                            r_data(15 downto 0) <= std_logic_vector(to_unsigned(DEPTH, 16));
                            r_data(23 downto 16) <= std_logic_vector(to_unsigned(CLK_FREQ_MHZ, 8));
                            r_data(31 downto 24) <= x"01";
                        when "0001" => -- CONTROL
                            r_data <= control_reg;
                        when "0010" => -- STATUS
                            r_data(0) <= running;
                            r_data(1) <= triggered;
                            r_data(2) <= done;
                            r_data(3) <= wrapped;
                            r_data(31 downto 16) <= std_logic_vector(entries);
                        when "0011" => -- POSTTRIG
                            r_data(15 downto 0) <= std_logic_vector(posttrig_reg);
                        when "0100" => -- WRPTR
                            r_data(ABITS - 1 downto 0) <= std_logic_vector(wrptr);
                        when "0101" => -- TRIGPTR
                            r_data(ABITS - 1 downto 0) <= std_logic_vector(trigptr);
                        when "0110" => -- MASK0
                            r_data <= mask0;
                        when "0111" => -- VALUE0
                            r_data <= value0;
                        when "1000" => -- MASK1
                            r_data(8 downto 0) <= mask1;
                        when "1001" => -- VALUE1
                            r_data(8 downto 0) <= value1;
                        when "1010" => -- LIVE0
                            r_data <= w0;
                        when "1011" => -- LIVE1
                            r_data <= w1;
                        when others =>
                            null;
                    end case;
                end if;
            elsif r_valid = '1' and s_axi_rready = '1' then
                r_valid <= '0';
            end if;
        end if;
    end if;
end process;

end Behavioral;
