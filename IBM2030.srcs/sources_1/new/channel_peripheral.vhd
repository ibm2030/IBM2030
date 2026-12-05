----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 11/21/2026 10:30:34 AM
-- Design Name: 
-- Module Name: channel_peripheral - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: 
-- 
-- Dependencies: 
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--
-- Register Map (AXI4-Lite slave S_AXI, 32-bit, 16K address space)
-- ---------------------------------------------------------------
-- All registers are 32 bits. Every access gets an OKAY response.
-- Unused offsets below 0x2000 read as 0 and ignore writes.
--
--   Offset         Name      Access  Contents
--   0x0000         CONFIG    RO      [7:0]   DEVICE_ADDRESS
--                                    [8]     HIGH_PRIORITY (1 = high, 0 = low)
--                                    [31:9]  0
--   0x0004         BUFSIZE   RO      BUFFER_SIZE in bytes (0-8192)
--   0x0008         CONTROL   RW      [0]     GO (write 1, reads 0): accept the pending
--                                            command and start it, using the
--                                            fields below and LENGTH
--                                    [1]     INPUT: 1 = Input (buffer to channel, e.g.
--                                            Read, Sense), 0 = Output (channel to buffer)
--                                    [2]     BURST: 1 = Burst mode, 0 = Multiplex mode
--                                    [3]     ATTENTION (write 1, reads 0): present
--                                            Attention status when no transfer is active
--                                    [4]     CLEAR (write 1, reads 0): clear DONE,
--                                            STOPPED, RESET and HALTED
--                                    [15:8]  Extra ending status bits, OR'd into
--                                            Channel End + Device End (e.g. 0x02 Unit
--                                            Check, 0x01 Unit Exception)
--                                    Byte writes supported. Reset value 0.
--   0x000C         STATUS    RO      [7:0]   Last command accepted from the channel
--                                            (not Test I/O or a command refused as busy)
--                                    [8]     CMD_PENDING: command waiting for GO (irq)
--                                    [9]     BUSY: operation in progress
--                                    [10]    DONE: ending status accepted (irq)
--                                    [11]    STOPPED: channel stopped the transfer
--                                            (Command Out in reply to Service In)
--                                    [12]    ATTN_PENDING: Attention not yet accepted
--                                    [13]    CONNECTED: Operational In is up
--                                    [14]    RESET: System Reset (Operational Out down)
--                                    [15]    HALTED: Interface Disconnect
--                                    [29:16] COUNT: bytes transferred
--   0x0010         BYTETIME  RW      Byte transfer time in microseconds (1-1000000).
--                                    Reset value BYTE_TRANSFER_TIME. Byte writes
--                                    supported; a write whose result is outside
--                                    1-1000000 is ignored.
--   0x0014         LENGTH    RW      [13:0]  Input: bytes to send. Output: most bytes
--                                            to accept. Limited to BUFFER_SIZE; 0 ends
--                                            the command at once with no data.
--   0x0018         STATE     RO      Debug: [3:0] state, [8] OPL_IN, [9] ADR_IN,
--                                    [10] STA_IN, [11] SRV_IN, [12] REQ_IN,
--                                    [16] ADR_OUT, [17] CMD_OUT, [18] SRV_OUT,
--                                    [19] OPL_OUT, [20] select at our interception
--                                    point, [21] select blocked, [31:24] Bus Out
--   0x001C-0x1FFF  -         -       Reserved, read as 0
--   0x2000-0x3FFF  BUFFER    RW      Data buffer, BUFFER_SIZE bytes in block RAM,
--                                    byte writes supported. Offsets beyond
--                                    BUFFER_SIZE read as 0 and ignore writes.
--
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity channel_peripheral is
    Generic (
           -- Device address on the channel, 0x00-0xFF
           DEVICE_ADDRESS : STD_LOGIC_VECTOR(7 downto 0) := x"00";
           -- Data buffer size in bytes, 0-8192 (0 = no buffer)
           BUFFER_SIZE : integer range 0 to 8192 := 0;
           -- Selection priority: true = high, false = low
           HIGH_PRIORITY : boolean := false;
           -- Byte transfer time in microseconds, 1-1000000. The default is a
           -- 600 cpm card reader: 600 cards/min x 80 columns = 800 bytes/s
           BYTE_TRANSFER_TIME : integer range 1 to 1000000 := 1250;
           -- s_axi_aclk frequency in MHz, used to time BYTETIME in microseconds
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
           s_axi_awaddr : in STD_LOGIC_VECTOR (13 downto 0);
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
           s_axi_araddr : in STD_LOGIC_VECTOR (13 downto 0);
           s_axi_arprot : in STD_LOGIC_VECTOR (2 downto 0);
           s_axi_arvalid : in STD_LOGIC;
           s_axi_arready : out STD_LOGIC;
           s_axi_rdata : out STD_LOGIC_VECTOR (31 downto 0);
           s_axi_rresp : out STD_LOGIC_VECTOR (1 downto 0);
           s_axi_rvalid : out STD_LOGIC;
           s_axi_rready : in STD_LOGIC;

           -- Interrupt to the Processor System: a command is waiting (STATUS.CMD_PENDING)
           -- or a transfer has ended (STATUS.DONE). Level, active high.
           irq : out STD_LOGIC);
end channel_peripheral;

architecture Behavioral of channel_peripheral is

attribute X_INTERFACE_INFO : string;
attribute X_INTERFACE_MODE : string;
attribute X_INTERFACE_PARAMETER : string;

attribute X_INTERFACE_MODE of CPU_ADR_OUT : signal is "slave"; -- From CPU to Peripheral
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

attribute X_INTERFACE_MODE of CHAN_ADR_OUT : signal is "master"; -- From Periperal to next Peripheral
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
attribute X_INTERFACE_PARAMETER of s_axi_awaddr : signal is "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 14";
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

-- Data buffer: 32-bit words, at least one so the array is never null
constant BUF_WORDS : integer := (BUFFER_SIZE + 3) / 4;
function at_least_one(n : integer) return integer is
begin
    if n < 1 then
        return 1;
    end if;
    return n;
end function;
-- RAM depth: the next power of two of BUF_WORDS (at least 2), addressed by the
-- low BUF_ABITS bits of the word index; accesses beyond BUFFER_SIZE are masked
function clog2(n : integer) return integer is
    variable r : integer := 1;
begin
    while 2**r < n loop
        r := r + 1;
    end loop;
    return r;
end function;
constant BUF_ABITS : integer := clog2(at_least_one(BUF_WORDS));
type buffer_type is array (0 to 2**BUF_ABITS - 1) of std_logic_vector(31 downto 0);
-- True dual-port block RAM: port A for AXI, port B for the channel state machine
shared variable buf : buffer_type := (others => (others => '0'));
signal buf_q : std_logic_vector(31 downto 0) := (others => '0');
signal buf_a_addr : unsigned(BUF_ABITS - 1 downto 0);
signal buf_a_we : std_logic_vector(3 downto 0);
signal buf_a_en : std_logic;

-- CONTROL register: stored fields; GO, ATTENTION and CLEAR are one-cycle pulses
signal control_reg : std_logic_vector(31 downto 0) := (others => '0');
signal go_pulse, attn_pulse, clear_pulse : std_logic := '0';
signal length_reg : unsigned(13 downto 0) := (others => '0');

-- Channel side ---------------------------------------------------------------

-- Status byte bits (IBM bit 0 = 0x80)
constant ST_ATTENTION : std_logic_vector(7 downto 0) := x"80";
constant ST_BUSY      : std_logic_vector(7 downto 0) := x"10";
constant ST_CE_DE     : std_logic_vector(7 downto 0) := x"0C"; -- Channel End + Device End

type cp_state_type is (S_IDLE, S_ADR_IN, S_ADR_END, S_WAIT_PS, S_STATUS, S_STATUS_TAG,
                       S_STATUS_END, S_BURST_WAIT, S_SERVICE, S_SERVICE_TAG, S_SERVICE_END);
type status_kind_type is (K_INITIAL, K_ENDING, K_ATTN, K_OTHER);
signal st : cp_state_type := S_IDLE;
signal kind : status_kind_type := K_OTHER;

-- Outbound tags and bus from the CPU, synchronised to s_axi_aclk
signal sync1, sync2 : std_logic_vector(13 downto 0) := (others => '0');
attribute ASYNC_REG : string;
attribute ASYNC_REG of sync1 : signal is "TRUE";
attribute ASYNC_REG of sync2 : signal is "TRUE";
-- The tags pass through one more stage than Bus Out (see SYNC)
signal tags3 : std_logic_vector(13 downto 9) := (others => '0');
signal adr_out_s, cmd_out_s, srv_out_s, opl_out_s, sel_point_s : std_logic;
signal bus_out_s : std_logic_vector(8 downto 0);
signal adr_out_d : std_logic := '0';
signal sel_point : std_logic;   -- select signal at our interception point
signal sel_block : std_logic := '0';
signal want_sel : std_logic;

-- Inbound tags and bus driven by this device (OR'd with the rest of the channel)
signal my_opl_in, my_adr_in, my_sta_in, my_srv_in, my_req_in : std_logic := '0';
signal my_bus : std_logic_vector(8 downto 0) := (others => '0');

-- Transfer state
signal sel_initial : std_logic := '0';          -- selected by the channel (Address Out), not reconnecting
signal command : std_logic_vector(7 downto 0) := (others => '0');      -- last command accepted
signal cmd_byte : std_logic_vector(7 downto 0) := (others => '0');     -- command byte of this selection
signal cmd_pending, xfer_active, xfer_input, xfer_burst : std_logic := '0';
signal status_pending, attn_pending, stacked : std_logic := '0';
signal done_flag, stopped_flag, reset_flag, halted_flag : std_logic := '0';
signal stat, pend_stat, extra_status : std_logic_vector(7 downto 0) := (others => '0');
signal count, xfer_len : unsigned(13 downto 0) := (others => '0');

-- Buffer port B
signal buf_b_q : std_logic_vector(31 downto 0) := (others => '0');
signal buf_b_we : std_logic_vector(3 downto 0) := (others => '0');   -- byte lane enables
signal buf_b_addr : unsigned(13 downto 0) := (others => '0');        -- byte address
signal buf_b_data : std_logic_vector(7 downto 0) := (others => '0');

-- Byte timer
signal timer_start, timer_done : std_logic := '0';
signal timer_us : unsigned(19 downto 0) := (others => '0');
signal timer_pre : integer range 0 to 255 := 0;

-- Channel bus <-> byte. Bus bit i is IBM bit i (bit 0 most significant), bit 8 odd parity.
function bus_to_byte(b : std_logic_vector(8 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(7 downto 0);
begin
    for i in 0 to 7 loop
        r(7 - i) := b(i);
    end loop;
    return r;
end function;

function byte_to_bus(d : std_logic_vector(7 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(8 downto 0);
    variable p : std_logic := '1';
begin
    for i in 0 to 7 loop
        r(i) := d(7 - i);
        p := p xor d(7 - i);
    end loop;
    r(8) := p;
    return r;
end function;

function bool_to_sl(b : boolean) return std_logic is
begin
    if b then
        return '1';
    end if;
    return '0';
end function;

-- Byte lane 0-3 of a buffer word
function word_byte(w : std_logic_vector(31 downto 0); lane : unsigned(1 downto 0)) return std_logic_vector is
begin
    case lane is
        when "00" => return w(7 downto 0);
        when "01" => return w(15 downto 8);
        when "10" => return w(23 downto 16);
        when others => return w(31 downto 24);
    end case;
end function;

function state_number(s : cp_state_type) return std_logic_vector is
begin
    return std_logic_vector(to_unsigned(cp_state_type'pos(s), 4));
end function;

-- Byte transfer time in microseconds: BYTE_TRANSFER_TIME at reset, then set by software
constant BYTE_TIME_DEFAULT : std_logic_vector(31 downto 0) := std_logic_vector(to_unsigned(BYTE_TRANSFER_TIME, 32));
signal byte_time_reg : std_logic_vector(31 downto 0) := BYTE_TIME_DEFAULT;

-- AXI4-Lite handshake state
signal aw_ready, b_valid : std_logic := '0';
signal ar_ready, r_valid, rd_pending : std_logic := '0';
signal rd_addr : std_logic_vector(13 downto 0) := (others => '0');
signal r_data : std_logic_vector(31 downto 0) := (others => '0');
signal wr_en, rd_en : std_logic;

-- Word index into the buffer, or -1 if outside it
function buf_index(addr : std_logic_vector(13 downto 0)) return integer is
    variable i : integer;
begin
    if addr(13) = '1' then
        i := to_integer(unsigned(addr(12 downto 2)));
        if i < BUF_WORDS then
            return i;
        end if;
    end if;
    return -1;
end function;

begin

-- AXI4-Lite slave. A write is taken when address and data are both valid;
-- a read takes one cycle for the buffer RAM before RVALID.
-- The buffer has one AXI port, so a read waits while a write is taken.
wr_en <= s_axi_awvalid and s_axi_wvalid and not aw_ready and not b_valid;
rd_en <= s_axi_arvalid and not ar_ready and not rd_pending and not r_valid and not wr_en;

s_axi_awready <= aw_ready;
s_axi_wready <= aw_ready;
s_axi_bvalid <= b_valid;
s_axi_bresp <= "00"; -- OKAY
s_axi_arready <= ar_ready;
s_axi_rvalid <= r_valid;
s_axi_rdata <= r_data;
s_axi_rresp <= "00"; -- OKAY

AXI_HANDSHAKE: process (s_axi_aclk)
    variable new_time : std_logic_vector(31 downto 0);
begin
    if rising_edge(s_axi_aclk) then
        if s_axi_aresetn = '0' then
            aw_ready <= '0';
            b_valid <= '0';
            ar_ready <= '0';
            r_valid <= '0';
            rd_pending <= '0';
            control_reg <= (others => '0');
            byte_time_reg <= BYTE_TIME_DEFAULT;
            length_reg <= (others => '0');
            go_pulse <= '0';
            attn_pulse <= '0';
            clear_pulse <= '0';
        else
            go_pulse <= '0';
            attn_pulse <= '0';
            clear_pulse <= '0';
            -- Write channel
            aw_ready <= wr_en;
            if wr_en = '1' then
                b_valid <= '1';
                if s_axi_awaddr(13 downto 2) = "000000000010" then -- 0x0008 CONTROL
                    for b in 0 to 3 loop
                        if s_axi_wstrb(b) = '1' then
                            control_reg(8*b+7 downto 8*b) <= s_axi_wdata(8*b+7 downto 8*b);
                        end if;
                    end loop;
                    if s_axi_wstrb(0) = '1' then
                        -- Action bits are pulses and are not stored
                        go_pulse <= s_axi_wdata(0);
                        attn_pulse <= s_axi_wdata(3);
                        clear_pulse <= s_axi_wdata(4);
                        control_reg(0) <= '0';
                        control_reg(3) <= '0';
                        control_reg(4) <= '0';
                    end if;
                end if;
                if s_axi_awaddr(13 downto 2) = "000000000101" then -- 0x0014 LENGTH
                    if s_axi_wstrb(0) = '1' then
                        length_reg(7 downto 0) <= unsigned(s_axi_wdata(7 downto 0));
                    end if;
                    if s_axi_wstrb(1) = '1' then
                        length_reg(13 downto 8) <= unsigned(s_axi_wdata(13 downto 8));
                    end if;
                end if;
                if s_axi_awaddr(13 downto 2) = "000000000100" then -- 0x0010 BYTETIME
                    -- Merge the written bytes, then keep the result only if it is in range
                    new_time := byte_time_reg;
                    for b in 0 to 3 loop
                        if s_axi_wstrb(b) = '1' then
                            new_time(8*b+7 downto 8*b) := s_axi_wdata(8*b+7 downto 8*b);
                        end if;
                    end loop;
                    if unsigned(new_time) >= 1 and unsigned(new_time) <= 1000000 then
                        byte_time_reg <= new_time;
                    end if;
                end if;
            elsif b_valid = '1' and s_axi_bready = '1' then
                b_valid <= '0';
            end if;

            -- Read channel
            ar_ready <= rd_en;
            if rd_en = '1' then
                rd_addr <= s_axi_araddr;
                rd_pending <= '1';
            elsif rd_pending = '1' then
                rd_pending <= '0';
                r_valid <= '1';
                if rd_addr(13) = '1' then
                    if buf_index(rd_addr) >= 0 then
                        r_data <= buf_q;
                    else
                        r_data <= (others => '0');   -- beyond BUFFER_SIZE
                    end if;
                elsif rd_addr(12 downto 5) /= "00000000" then -- 0x0020-0x1FFF reserved
                    r_data <= (others => '0');
                else
                    case rd_addr(4 downto 2) is
                        when "000" => -- CONFIG
                            r_data <= (others => '0');
                            r_data(7 downto 0) <= DEVICE_ADDRESS;
                            if HIGH_PRIORITY then
                                r_data(8) <= '1';
                            end if;
                        when "001" => -- BUFSIZE
                            r_data <= std_logic_vector(to_unsigned(BUFFER_SIZE, 32));
                        when "010" => -- CONTROL
                            r_data <= control_reg;
                        when "011" => -- STATUS
                            r_data <= (others => '0');
                            r_data(7 downto 0) <= command;
                            r_data(8) <= cmd_pending;
                            r_data(9) <= xfer_active;
                            r_data(10) <= done_flag;
                            r_data(11) <= stopped_flag;
                            r_data(12) <= attn_pending;
                            r_data(13) <= my_opl_in;
                            r_data(14) <= reset_flag;
                            r_data(15) <= halted_flag;
                            r_data(29 downto 16) <= std_logic_vector(count);
                        when "100" => -- BYTETIME
                            r_data <= byte_time_reg;
                        when "101" => -- LENGTH
                            r_data <= (others => '0');
                            r_data(13 downto 0) <= std_logic_vector(length_reg);
                        when "110" => -- STATE (debug)
                            r_data <= (others => '0');
                            r_data(3 downto 0) <= state_number(st);
                            r_data(8) <= my_opl_in;
                            r_data(9) <= my_adr_in;
                            r_data(10) <= my_sta_in;
                            r_data(11) <= my_srv_in;
                            r_data(12) <= my_req_in;
                            r_data(16) <= adr_out_s;
                            r_data(17) <= cmd_out_s;
                            r_data(18) <= srv_out_s;
                            r_data(19) <= opl_out_s;
                            r_data(20) <= sel_point_s;
                            r_data(21) <= sel_block;
                            r_data(31 downto 24) <= bus_to_byte(bus_out_s);
                        when others => -- unused
                            r_data <= (others => '0');
                    end case;
                end if;
            elsif r_valid = '1' and s_axi_rready = '1' then
                r_valid <= '0';
            end if;
        end if;
    end if;
end process;

-- Data buffer port A: AXI. One address: the write address when a write is
-- taken, otherwise the read address. Writes beyond BUFFER_SIZE are dropped.
buf_a_addr <= unsigned(s_axi_awaddr(BUF_ABITS + 1 downto 2)) when wr_en = '1'
         else unsigned(s_axi_araddr(BUF_ABITS + 1 downto 2));
buf_a_en <= wr_en or rd_en;
buf_a_we <= s_axi_wstrb when wr_en = '1' and buf_index(s_axi_awaddr) >= 0 else "0000";

BUFFER_PORT_A: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        if buf_a_en = '1' then
            buf_q <= buf(to_integer(buf_a_addr));
            for b in 0 to 3 loop
                if buf_a_we(b) = '1' then
                    buf(to_integer(buf_a_addr))(8*b+7 downto 8*b) := s_axi_wdata(8*b+7 downto 8*b);
                end if;
            end loop;
        end if;
    end if;
end process;

-- Data buffer port B: channel state machine. Byte n of the buffer is byte lane
-- n mod 4 of word n / 4, as seen from AXI (little-endian). buf_b_addr follows
-- count; the state machine never goes beyond BUFFER_SIZE.
BUFFER_PORT_B: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        buf_b_q <= buf(to_integer(buf_b_addr(BUF_ABITS + 1 downto 2)));
        for b in 0 to 3 loop
            if buf_b_we(b) = '1' then
                buf(to_integer(buf_b_addr(BUF_ABITS + 1 downto 2)))(8*b+7 downto 8*b) := buf_b_data;
            end if;
        end loop;
    end if;
end process;

-- Channel Peripheral State Machine
--
-- Implements the device side of the S/360 I/O interface (GA22-6974) as seen
-- by the Model 30 multiplexor channel in FMD2030_5-08D.vhd:
--
-- Selection: Select Out passes along the chain and returns as Select In from
-- channel_terminator. A HIGH_PRIORITY device takes the selection on the
-- outbound Select Out; a low priority device lets Select Out pass and takes it
-- on the returning Select In. A device wants the selection when Address Out
-- is up with its address on Bus Out (initial selection), or when it has
-- Request In up and Address Out is down (reconnection). It then blocks the
-- select signal from going further, raises Operational In, puts its address
-- on Bus In and raises Address In. The CPU drops Select Out when Address In
-- rises, so the device stays selected by holding Operational In.
--
-- Initial selection: the channel answers Address In with Command Out and the
-- command byte on Bus Out. The device presents initial status 00 at once,
-- without waiting for the Processor System (PS): the Model 30 gives up on a
-- device that has not presented initial status about 200 us after Command
-- Out, and raises Address Out (Interface Disconnect). The command is placed in
-- STATUS (CMD_PENDING) and the device disconnects once the status is accepted.
-- The PS then writes GO (CONTROL bit 0) with the direction (Input/Output),
-- mode (Burst/Multiplex), extra ending status bits and LENGTH, and the device
-- reconnects with Request In for the data. With LENGTH 0 there is no data: the
-- device reconnects and presents Channel End + Device End (plus the extra
-- status bits, e.g. Unit Check for a rejected command) as ending status.
-- Command 00 (Test I/O), and any command while a command is pending or a
-- transfer is active, are answered without the PS.
--
-- Data transfer: one byte every BYTETIME microseconds. Input: the byte from
-- the buffer goes on Bus In with Service In, and the channel takes it with
-- Service Out. Output: the device raises Service In and takes the byte from
-- Bus Out when Service Out rises. Command Out instead of Service Out is Stop.
-- Burst mode stays connected for the whole transfer; Multiplex mode drops
-- Operational In after each byte and reconnects with Request In for the next.
--
-- Ending: after LENGTH bytes, or Stop, the device presents Channel End +
-- Device End (plus CONTROL[15:8]) with Status In. Service Out accepts it and
-- STATUS.DONE is set; Command Out stacks it, and it is presented again later
-- through Request In.
--
-- Attention: CONTROL bit 3 makes the device request selection and present
-- Attention status (0x80) once no transfer is active.
--
-- Interface Disconnect: Address Out while this device is connected (and not
-- being selected) ends the operation; STATUS.HALTED is set and Channel End +
-- Device End is presented later. If it comes while the initial status of a
-- new command is being presented, the command is dropped (CMD_PENDING clears)
-- and no status is presented for it. Operational Out down (System Reset)
-- resets the channel side and sets STATUS.RESET.
--
-- DONE, STOPPED, HALTED and the byte count of an operation stay as they are
-- until GO starts the next one, so the PS can read them even if the channel
-- has already sent another command.
--
-- All channel inputs are synchronised to s_axi_aclk, which also runs this state
-- machine; the CPU must hold each Bus Out value stable while its tag is up.
--
-- The CPU sets Bus Out and raises Address Out, Command Out or Service Out on the
-- same sysclk edge (Bus Out is cleared at T1 and set at T2, with the tag). The
-- clocks are unrelated, so sync1 can catch the tag up while some Bus Out bits
-- are still 0: a byte with bits missing. So the tags take one more stage than
-- Bus Out: when a tag is first seen up, Bus Out was sampled a whole s_axi_aclk
-- cycle after the edge that changed it.

-- Synchronise the outbound tags and bus
SYNC: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        sync1 <= sel_point & CPU_OPL_OUT & CPU_SRV_OUT & CPU_CMD_OUT & CPU_ADR_OUT & CPU_BUS_OUT;
        sync2 <= sync1;
        tags3 <= sync2(13 downto 9);
    end if;
end process;
bus_out_s   <= sync2(8 downto 0);
adr_out_s   <= tags3(9);
cmd_out_s   <= tags3(10);
srv_out_s   <= tags3(11);
opl_out_s   <= tags3(12);
sel_point_s <= tags3(13);

-- Select interception point, and passing select on when not taking it
HIGH_PRIORITY_SELECT: if HIGH_PRIORITY generate
    sel_point   <= CPU_SEL_OUT;
    CHAN_SEL_OUT <= CPU_SEL_OUT and not sel_block;
    CPU_SEL_IN  <= CHAN_SEL_IN;
end generate;
LOW_PRIORITY_SELECT: if not HIGH_PRIORITY generate
    sel_point   <= CHAN_SEL_IN;
    CHAN_SEL_OUT <= CPU_SEL_OUT;
    CPU_SEL_IN  <= CHAN_SEL_IN and not sel_block;
end generate;

-- Want the selection: initial selection of our address, or reconnection
want_sel <= (adr_out_s and bool_to_sl(bus_to_byte(bus_out_s) = DEVICE_ADDRESS))
         or (my_req_in and not adr_out_s);

-- Other outbound signals pass straight through to the next device
CHAN_ADR_OUT <= CPU_ADR_OUT;
CHAN_CMD_OUT <= CPU_CMD_OUT;
CHAN_SRV_OUT <= CPU_SRV_OUT;
CHAN_OPL_OUT <= CPU_OPL_OUT;
CHAN_HLD_OUT <= CPU_HLD_OUT;
CHAN_SUP_OUT <= CPU_SUP_OUT;
CHAN_MTR_OUT <= CPU_MTR_OUT;
CHAN_CLK_OUT <= CPU_CLK_OUT;
CHAN_BUS_OUT <= CPU_BUS_OUT;

-- Inbound signals: this device's tags and bus OR'd with the rest of the channel
CPU_ADR_IN <= CHAN_ADR_IN or my_adr_in;
CPU_STA_IN <= CHAN_STA_IN or my_sta_in;
CPU_SRV_IN <= CHAN_SRV_IN or my_srv_in;
CPU_OPL_IN <= CHAN_OPL_IN or my_opl_in;
CPU_REQ_IN <= CHAN_REQ_IN or my_req_in;
CPU_MTR_IN <= CHAN_MTR_IN;
CPU_BUS_IN <= CHAN_BUS_IN or my_bus;

irq <= cmd_pending or done_flag;

-- Byte timer: timer_done rises BYTETIME microseconds after timer_start
BYTE_TIMER: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        if s_axi_aresetn = '0' then
            timer_done <= '0';
        elsif timer_start = '1' then
            timer_us <= unsigned(byte_time_reg(19 downto 0));
            timer_pre <= 0;
            timer_done <= '0';
        elsif timer_done = '0' then
            if timer_pre = CLK_FREQ_MHZ - 1 then
                timer_pre <= 0;
                if timer_us <= 1 then
                    timer_done <= '1';
                else
                    timer_us <= timer_us - 1;
                end if;
            else
                timer_pre <= timer_pre + 1;
            end if;
        end if;
    end if;
end process;

CHANNEL_FSM: process (s_axi_aclk)
    variable len : unsigned(13 downto 0);
begin
    if rising_edge(s_axi_aclk) then
        timer_start <= '0';
        buf_b_we <= "0000";
        buf_b_addr <= count;     -- buffer port B follows the byte count
        adr_out_d <= adr_out_s;

        -- Decide whether to take the next selection while the select signal is
        -- down; hold the decision while it is up so it cannot glitch
        if sel_point = '0' and sel_point_s = '0' then
            sel_block <= want_sel or my_opl_in;
        end if;

        if s_axi_aresetn = '0' or opl_out_s = '0' then
            -- AXI reset, or System Reset from the channel (Operational Out down)
            st <= S_IDLE;
            my_opl_in <= '0';
            my_adr_in <= '0';
            my_sta_in <= '0';
            my_srv_in <= '0';
            my_req_in <= '0';
            my_bus <= (others => '0');
            sel_block <= '0';
            cmd_pending <= '0';
            xfer_active <= '0';
            status_pending <= '0';
            attn_pending <= '0';
            count <= (others => '0');
            if s_axi_aresetn = '0' then
                done_flag <= '0';
                stopped_flag <= '0';
                halted_flag <= '0';
                reset_flag <= '0';
                command <= (others => '0');
            else
                reset_flag <= '1';
            end if;

        elsif my_opl_in = '1' and adr_out_s = '1' and adr_out_d = '0' and st /= S_ADR_IN then
            -- Interface Disconnect: drop off the channel; present ending status later
            st <= S_IDLE;
            my_opl_in <= '0';
            my_adr_in <= '0';
            my_sta_in <= '0';
            my_srv_in <= '0';
            my_bus <= (others => '0');
            halted_flag <= '1';
            if kind = K_INITIAL and (st = S_STATUS or st = S_STATUS_TAG) then
                -- Initial status not accepted: the command was never started.
                -- Drop it, even if GO has already come.
                cmd_pending <= '0';
                xfer_active <= '0';
                status_pending <= '0';
            elsif xfer_active = '1' then
                status_pending <= '1';
                pend_stat <= ST_CE_DE or extra_status;
            end if;

        else
            -- GO: start the pending command. Its initial status has been (or
            -- is being) presented; the transfer, or the ending status for
            -- LENGTH 0, follows through Request In.
            if go_pulse = '1' and cmd_pending = '1' then
                cmd_pending <= '0';
                xfer_input <= control_reg(1);
                xfer_burst <= control_reg(2);
                extra_status <= control_reg(15 downto 8);
                if length_reg > to_unsigned(BUFFER_SIZE, 14) then
                    len := to_unsigned(BUFFER_SIZE, 14);
                else
                    len := length_reg;
                end if;
                xfer_len <= len;
                count <= (others => '0');
                done_flag <= '0';
                stopped_flag <= '0';
                halted_flag <= '0';
                xfer_active <= '1';
                if len = 0 then
                    status_pending <= '1';
                    pend_stat <= ST_CE_DE or control_reg(15 downto 8);
                else
                    timer_start <= '1';
                end if;
            end if;

            -- Requests from the Processor System
            if clear_pulse = '1' then
                done_flag <= '0';
                stopped_flag <= '0';
                reset_flag <= '0';
                halted_flag <= '0';
            end if;
            if attn_pulse = '1' then
                attn_pending <= '1';
            end if;

            case st is

            when S_IDLE =>
                -- Not connected. Ask for selection when there is status to
                -- present, Attention, or the next byte of a Multiplex transfer.
                if status_pending = '1' or (attn_pending = '1' and xfer_active = '0' and cmd_pending = '0')
                   or (xfer_active = '1' and timer_done = '1' and timer_start = '0') then
                    my_req_in <= '1';
                else
                    my_req_in <= '0';
                end if;
                if sel_point_s = '1' and sel_block = '1' then
                    -- Selected: connect and identify ourselves
                    sel_initial <= adr_out_s;
                    my_req_in <= '0';
                    my_opl_in <= '1';
                    my_bus <= byte_to_bus(DEVICE_ADDRESS);
                    st <= S_ADR_IN;
                end if;

            when S_ADR_IN =>
                -- Address In up (one cycle after the bus); wait for Command Out
                my_adr_in <= '1';
                if my_adr_in = '1' and cmd_out_s = '1' then
                    if sel_initial = '1' then
                        cmd_byte <= bus_to_byte(bus_out_s);
                    end if;
                    my_adr_in <= '0';
                    my_bus <= (others => '0');
                    st <= S_ADR_END;
                end if;

            when S_ADR_END =>
                if cmd_out_s = '0' then
                    if sel_initial = '1' then
                        if cmd_byte = x"00" then
                            -- Test I/O: present any pending status, else busy or zero
                            if status_pending = '1' then
                                stat <= pend_stat;
                                status_pending <= '0';
                                kind <= K_ENDING;
                            elsif attn_pending = '1' and xfer_active = '0' and cmd_pending = '0' then
                                stat <= ST_ATTENTION;
                                kind <= K_ATTN;
                            elsif xfer_active = '1' or cmd_pending = '1' then
                                stat <= ST_BUSY;
                                kind <= K_OTHER;
                            else
                                stat <= x"00";
                                kind <= K_OTHER;
                            end if;
                            st <= S_STATUS;
                        elsif xfer_active = '1' or status_pending = '1' or cmd_pending = '1' then
                            -- Already working on a command
                            stat <= ST_BUSY;
                            kind <= K_OTHER;
                            st <= S_STATUS;
                        else
                            -- New command: present initial status 00 now and
                            -- hand the command to the Processor System
                            -- (a Test I/O or a Busy reply later must not change
                            -- the command the PS is about to read)
                            command <= cmd_byte;
                            cmd_pending <= '1';
                            stat <= x"00";
                            kind <= K_INITIAL;
                            st <= S_STATUS;
                        end if;
                    else
                        -- Reconnection: carry on with what we asked for
                        if status_pending = '1' then
                            stat <= pend_stat;
                            status_pending <= '0';
                            kind <= K_ENDING;
                            st <= S_STATUS;
                        elsif attn_pending = '1' and xfer_active = '0' and cmd_pending = '0' then
                            stat <= ST_ATTENTION;
                            kind <= K_ATTN;
                            st <= S_STATUS;
                        elsif xfer_active = '1' then
                            st <= S_SERVICE;
                        else
                            stat <= x"00";
                            kind <= K_OTHER;
                            st <= S_STATUS;
                        end if;
                    end if;
                end if;

            when S_WAIT_PS =>
                -- Not used: initial status no longer waits for the PS. Kept so
                -- that the STATE register numbering (S360_FSM_NAMES) stays the same.
                st <= S_IDLE;

            when S_STATUS =>
                -- Status byte on Bus In, then Status In
                my_bus <= byte_to_bus(stat);
                st <= S_STATUS_TAG;

            when S_STATUS_TAG =>
                my_sta_in <= '1';
                if my_sta_in = '1' and (srv_out_s = '1' or cmd_out_s = '1') then
                    stacked <= cmd_out_s and not srv_out_s;   -- Command Out = stack
                    my_sta_in <= '0';
                    my_bus <= (others => '0');
                    st <= S_STATUS_END;
                end if;

            when S_STATUS_END =>
                if srv_out_s = '0' and cmd_out_s = '0' then
                    case kind is
                    when K_INITIAL =>
                        -- Command accepted. If GO has already come: with
                        -- LENGTH 0, present the ending status while still
                        -- connected; in Burst mode stay connected for the
                        -- transfer (the byte timer started at GO). Otherwise
                        -- disconnect; Request In brings the device back for
                        -- the data or the ending status.
                        if status_pending = '1' then
                            stat <= pend_stat;
                            status_pending <= '0';
                            kind <= K_ENDING;
                            st <= S_STATUS;
                        elsif xfer_active = '1' and xfer_burst = '1' then
                            st <= S_BURST_WAIT;
                        else
                            my_opl_in <= '0';
                            st <= S_IDLE;
                        end if;
                    when K_ENDING =>
                        my_opl_in <= '0';
                        st <= S_IDLE;
                        if stacked = '1' then
                            status_pending <= '1';
                            pend_stat <= stat;
                        else
                            xfer_active <= '0';
                            done_flag <= '1';
                        end if;
                    when K_ATTN =>
                        my_opl_in <= '0';
                        st <= S_IDLE;
                        if stacked = '0' then
                            attn_pending <= '0';
                        end if;
                    when K_OTHER =>
                        my_opl_in <= '0';
                        st <= S_IDLE;
                    end case;
                end if;

            when S_BURST_WAIT =>
                -- Burst mode: stay connected until the next byte is due
                if timer_done = '1' and timer_start = '0' then
                    st <= S_SERVICE;
                end if;

            when S_SERVICE =>
                -- Input: next buffer byte on Bus In (buf_b_q holds the word at count)
                if xfer_input = '1' then
                    my_bus <= byte_to_bus(word_byte(buf_b_q, count(1 downto 0)));
                end if;
                st <= S_SERVICE_TAG;

            when S_SERVICE_TAG =>
                my_srv_in <= '1';
                if my_srv_in = '1' and (srv_out_s = '1' or cmd_out_s = '1') then
                    if srv_out_s = '1' then
                        if xfer_input = '0' then
                            -- Output: store the byte from Bus Out at count
                            case count(1 downto 0) is
                                when "00" => buf_b_we <= "0001";
                                when "01" => buf_b_we <= "0010";
                                when "10" => buf_b_we <= "0100";
                                when others => buf_b_we <= "1000";
                            end case;
                            buf_b_data <= bus_to_byte(bus_out_s);
                        end if;
                        count <= count + 1;
                    else
                        stopped_flag <= '1';   -- Command Out = Stop
                    end if;
                    my_srv_in <= '0';
                    my_bus <= (others => '0');
                    st <= S_SERVICE_END;
                end if;

            when S_SERVICE_END =>
                if srv_out_s = '0' and cmd_out_s = '0' then
                    if stopped_flag = '1' or count = xfer_len then
                        -- End of transfer: present ending status while connected
                        stat <= ST_CE_DE or extra_status;
                        kind <= K_ENDING;
                        st <= S_STATUS;
                    else
                        timer_start <= '1';
                        if xfer_burst = '1' then
                            st <= S_BURST_WAIT;
                        else
                            my_opl_in <= '0';
                            st <= S_IDLE;
                        end if;
                    end if;
                end if;

            end case;
        end if;
    end if;
end process;

end Behavioral;

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity channel_terminator is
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
           CPU_BUS_IN : out STD_LOGIC_VECTOR (8 downto 0));
end channel_terminator;

architecture Behavioral of channel_terminator is

attribute X_INTERFACE_INFO : string;
attribute X_INTERFACE_MODE : string;

attribute X_INTERFACE_MODE of CPU_ADR_OUT : signal is "slave"; -- From CPU to Peripheral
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

begin

-- Select out returns as select in at the end of the channel
CPU_SEL_IN <= CPU_SEL_OUT;

-- Default (inactive) outputs
CPU_ADR_IN <= '0';
CPU_STA_IN <= '0';
CPU_SRV_IN <= '0';
CPU_OPL_IN <= '0';
CPU_REQ_IN <= '0';
CPU_MTR_IN <= '0';
CPU_BUS_IN <= (others => '0');

end Behavioral;
