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
--   0x0008         CONTROL   RW      Not used by the hardware yet; byte writes
--                                    (WSTRB) supported. Reset value 0.
--   0x000C         STATUS    RO      0 (reserved for channel status)
--   0x0010         BYTETIME  RW      Byte transfer time in microseconds (1-1000000).
--                                    Reset value BYTE_TRANSFER_TIME. Byte writes
--                                    supported; a write whose result is outside
--                                    1-1000000 is ignored.
--   0x0014-0x1FFF  -         -       Reserved, read as 0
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
           BYTE_TRANSFER_TIME : integer range 1 to 1000000 := 1250);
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
           
           OUT_ADR_OUT : out STD_LOGIC;
           OUT_ADR_IN : in STD_LOGIC;
           OUT_CMD_OUT : out STD_LOGIC;
           OUT_STA_IN : in STD_LOGIC;
           OUT_SRV_OUT : out STD_LOGIC;
           OUT_SRV_IN : in STD_LOGIC;
           OUT_OPL_OUT : out STD_LOGIC;
           OUT_OPL_IN : in STD_LOGIC;
           OUT_HLD_OUT : out STD_LOGIC;
           OUT_SEL_OUT : out STD_LOGIC;
           OUT_SEL_IN : in STD_LOGIC;
           OUT_SUP_OUT : out STD_LOGIC;
           OUT_REQ_IN : in STD_LOGIC;
           OUT_MTR_OUT : out STD_LOGIC;
           OUT_MTR_IN : in STD_LOGIC;
           OUT_CLK_OUT : out STD_LOGIC;
           OUT_BUS_OUT : out STD_LOGIC_VECTOR (8 downto 0);
           OUT_BUS_IN : in STD_LOGIC_VECTOR (8 downto 0);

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
           s_axi_rready : in STD_LOGIC);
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

attribute X_INTERFACE_MODE of OUT_ADR_OUT : signal is "master"; -- From Periperal to next Peripheral
attribute X_INTERFACE_INFO of OUT_ADR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT ADR_OUT"; 
attribute X_INTERFACE_INFO of OUT_ADR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT ADR_IN"; 
attribute X_INTERFACE_INFO of OUT_CMD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT CMD_OUT"; 
attribute X_INTERFACE_INFO of OUT_STA_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT STA_IN"; 
attribute X_INTERFACE_INFO of OUT_SRV_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT SRV_OUT"; 
attribute X_INTERFACE_INFO of OUT_SRV_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT SRV_IN"; 
attribute X_INTERFACE_INFO of OUT_OPL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT OPL_OUT"; 
attribute X_INTERFACE_INFO of OUT_OPL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT OPL_IN"; 
attribute X_INTERFACE_INFO of OUT_HLD_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT HLD_OUT"; 
attribute X_INTERFACE_INFO of OUT_SEL_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT SEL_OUT"; 
attribute X_INTERFACE_INFO of OUT_SEL_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT SEL_IN"; 
attribute X_INTERFACE_INFO of OUT_SUP_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT SUP_OUT";
attribute X_INTERFACE_INFO of OUT_REQ_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT REQ_IN"; 
attribute X_INTERFACE_INFO of OUT_MTR_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT MTR_OUT";
attribute X_INTERFACE_INFO of OUT_MTR_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT MTR_IN"; 
attribute X_INTERFACE_INFO of OUT_CLK_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT CLK_OUT";
attribute X_INTERFACE_INFO of OUT_BUS_OUT : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT BUS_OUT";
attribute X_INTERFACE_INFO of OUT_BUS_IN : signal is "ljw.me.uk:interface:s360_channel_rtl:1.0 OUT BUS_IN";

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

-- Data buffer: 32-bit words, at least one so the array is never null
constant BUF_WORDS : integer := (BUFFER_SIZE + 3) / 4;
function at_least_one(n : integer) return integer is
begin
    if n < 1 then
        return 1;
    end if;
    return n;
end function;
type buffer_type is array (0 to at_least_one(BUF_WORDS) - 1) of std_logic_vector(31 downto 0);
signal buf : buffer_type := (others => (others => '0'));
signal buf_q : std_logic_vector(31 downto 0) := (others => '0');

signal control_reg : std_logic_vector(31 downto 0) := (others => '0');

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
        else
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
                    r_data <= buf_q;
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
                        when "100" => -- BYTETIME
                            r_data <= byte_time_reg;
                        when others => -- STATUS, unused
                            r_data <= (others => '0');
                    end case;
                end if;
            elsif r_valid = '1' and s_axi_rready = '1' then
                r_valid <= '0';
            end if;
        end if;
    end if;
end process;

-- Data buffer (block RAM with byte writes)
BUFFER_RAM: process (s_axi_aclk)
    variable wi, ri : integer;
begin
    if rising_edge(s_axi_aclk) then
        wi := buf_index(s_axi_awaddr);
        if wr_en = '1' and wi >= 0 then
            for b in 0 to 3 loop
                if s_axi_wstrb(b) = '1' then
                    buf(wi)(8*b+7 downto 8*b) <= s_axi_wdata(8*b+7 downto 8*b);
                end if;
            end loop;
        end if;
        ri := buf_index(s_axi_araddr);
        if rd_en = '1' then
            if ri >= 0 then
                buf_q <= buf(ri);
            else
                buf_q <= (others => '0');
            end if;
        end if;
    end if;
end process;

-- Channel Peripheral State Machine


-- Pass everything through until the peripheral logic is added, so an
-- unimplemented peripheral is transparent on the channel
-- Towards the next peripheral
OUT_ADR_OUT <= CPU_ADR_OUT;
OUT_CMD_OUT <= CPU_CMD_OUT;
OUT_SRV_OUT <= CPU_SRV_OUT;
OUT_OPL_OUT <= CPU_OPL_OUT;
OUT_HLD_OUT <= CPU_HLD_OUT;
OUT_SEL_OUT <= CPU_SEL_OUT;
OUT_SUP_OUT <= CPU_SUP_OUT;
OUT_MTR_OUT <= CPU_MTR_OUT;
OUT_CLK_OUT <= CPU_CLK_OUT;
OUT_BUS_OUT <= CPU_BUS_OUT;

-- Towards the CPU
CPU_ADR_IN <= OUT_ADR_IN;
CPU_STA_IN <= OUT_STA_IN;
CPU_SRV_IN <= OUT_SRV_IN;
CPU_OPL_IN <= OUT_OPL_IN;
CPU_SEL_IN <= OUT_SEL_IN;
CPU_REQ_IN <= OUT_REQ_IN;
CPU_MTR_IN <= OUT_MTR_IN;
CPU_BUS_IN <= OUT_BUS_IN;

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
