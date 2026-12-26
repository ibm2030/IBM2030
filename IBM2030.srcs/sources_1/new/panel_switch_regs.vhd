---------------------------------------------------------------------------
--    Copyright 2026 Lawrence Wilkinson lawrence@ljw.me.uk
--
--    This file is part of LJW2030, a VHDL implementation of the IBM
--    System/360 Model 30.
--
--    LJW2030 is free software: you can redistribute it and/or modify
--    it under the terms of the GNU General Public License as published by
--    the Free Software Foundation, either version 3 of the License, or
--    (at your option) any later version.
--
--    LJW2030 is distributed in the hope that it will be useful,
--    but WITHOUT ANY WARRANTY; without even the implied warranty of
--    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
--    GNU General Public License for more details.
--
--    You should have received a copy of the GNU General Public License
--    along with LJW2030 .  If not, see <http://www.gnu.org/licenses/>.
--
---------------------------------------------------------------------------
--
--    File: panel_switch_regs.vhd
--    Description:
--    Front panel switches set by the Processor System. Each switch is a 32-bit
--    AXI4-Lite register; its value appears on PANEL_SWITCHES, which goes to the
--    PANEL_SWITCHES input of ibm2030. There each switch is ORed with the same
--    switch on the MAX7318 panel, so 0 leaves the panel switch in control.
--
--    Reading a switch's register gives the value written to it. The setting
--    the CPU is using reads at the offset plus 0x80, from PANEL_SWITCH_STATE
--    (ibm2030's output of the same name): the panel switch, the board
--    pushbuttons and slide switches and the written value together, after the
--    debounce. So it can differ from what was written, and a write shows there
--    only after the CPU has taken it (a pushbutton about 2 ms later).
--
--    Register map (offset, switch, bits, values):
--      0x00 Power Off          1  0 off, 1 on (pushbuttons: on = held down)
--      0x04 Interrupt          1
--      0x08 Start              1
--      0x0C Set IC             1
--      0x10 Check Reset        1
--      0x14 Stop               1
--      0x18 Interrupt Timer    1
--      0x1C Store              1
--      0x20 Lamp Test          1
--      0x24 Display            1
--      0x28 A                  4  0-F
--      0x2C B                  4
--      0x30 C                  4
--      0x34 D                  4
--      0x38 E                  5  0 MS, 1 LS, 2-14 inner ring, 15-26 outer ring
--      0x3C F                  4
--      0x40 G                  4
--      0x44 H                  4
--      0x48 J                  4
--      0x4C Rate               2  0 Process, 1 Instruction Step, 2 Single Cycle
--      0x50 Check Control      3  0 Process, 1 Diagnostic, 2 Disable, 3 Stop, 4 Restart
--      0x54 Address Compare    4  0 Process, 1-9
--      0x58 ROS Control        2  0 Process, 1 Inhibit CF Stop, 2 ROS Scan
--      0x5C Load               1
--      0x60 System Reset       1
--      0x64 ROAR Reset         1
--      0x7C INFO (read only)      0x5357_00nn: "SW" and nn, the number of switches
--      0x80-0xE4 (read only)      the settings in use of the switches at 0x00-0x64
--    The other offsets read as 0 and ignore writes. A write keeps only the
--    switch's bits; it does not check that the value is one the switch has.
--
--    Every written value is 0 after reset. PANEL_SWITCHES is not synchronised
--    here: ibm2030-switches.vhd synchronises it to its own clock.
--    PANEL_SWITCH_STATE is synchronised to s_axi_aclk here.
--
---------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity panel_switch_regs is
    Port ( -- To ibm2030 PANEL_SWITCHES
           PANEL_SWITCHES : out STD_LOGIC_VECTOR (60 downto 0);
           -- From ibm2030 PANEL_SWITCH_STATE: the settings in use, in the same bits
           PANEL_SWITCH_STATE : in STD_LOGIC_VECTOR (60 downto 0) := (others => '0');

           -- AXI4-Lite slave
           s_axi_aclk : in STD_LOGIC;
           s_axi_aresetn : in STD_LOGIC;
           s_axi_awaddr : in STD_LOGIC_VECTOR (11 downto 0);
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
           s_axi_araddr : in STD_LOGIC_VECTOR (11 downto 0);
           s_axi_arprot : in STD_LOGIC_VECTOR (2 downto 0);
           s_axi_arvalid : in STD_LOGIC;
           s_axi_arready : out STD_LOGIC;
           s_axi_rdata : out STD_LOGIC_VECTOR (31 downto 0);
           s_axi_rresp : out STD_LOGIC_VECTOR (1 downto 0);
           s_axi_rvalid : out STD_LOGIC;
           s_axi_rready : in STD_LOGIC);
end panel_switch_regs;

architecture Behavioral of panel_switch_regs is

attribute X_INTERFACE_INFO : string;
attribute X_INTERFACE_PARAMETER : string;
attribute X_INTERFACE_INFO of s_axi_aclk : signal is "xilinx.com:signal:clock:1.0 s_axi_aclk CLK";
attribute X_INTERFACE_PARAMETER of s_axi_aclk : signal is "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn";
attribute X_INTERFACE_INFO of s_axi_aresetn : signal is "xilinx.com:signal:reset:1.0 s_axi_aresetn RST";
attribute X_INTERFACE_PARAMETER of s_axi_aresetn : signal is "POLARITY ACTIVE_LOW";
attribute X_INTERFACE_PARAMETER of s_axi_awaddr : signal is "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12";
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

-- Width of each switch, in register order. Each takes the next bits of
-- PANEL_SWITCHES, starting at bit 0.
constant NUM_SWITCHES : integer := 26;
type width_array is array (0 to NUM_SWITCHES - 1) of integer range 1 to 5;
constant WIDTHS : width_array := (
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1,   -- Power Off .. Display
    4, 4, 4, 4,                     -- A, B, C, D
    5,                              -- E
    4, 4, 4, 4,                     -- F, G, H, J
    2, 3, 4, 2,                     -- Rate, Check Control, Address Compare, ROS Control
    1, 1, 1);                       -- Load, System Reset, ROAR Reset

function first_bit(n : integer) return integer is
    variable b : integer := 0;
begin
    for i in 0 to n - 1 loop
        b := b + WIDTHS(i);
    end loop;
    return b;
end function;

type value_array is array (0 to NUM_SWITCHES - 1) of std_logic_vector(4 downto 0);

-- The bits of each register that hold the switch value
function make_masks return value_array is
    variable m : value_array;
begin
    for i in 0 to NUM_SWITCHES - 1 loop
        m(i) := std_logic_vector(to_unsigned(2 ** WIDTHS(i) - 1, 5));
    end loop;
    return m;
end function;
constant MASKS : value_array := make_masks;

signal values : value_array := (others => (others => '0'));

-- PANEL_SWITCH_STATE synchronised, and split into switches like values
signal state_sync1, state_s : std_logic_vector(60 downto 0) := (others => '0');
attribute ASYNC_REG : string;
attribute ASYNC_REG of state_sync1 : signal is "TRUE";
attribute ASYNC_REG of state_s : signal is "TRUE";
signal state : value_array;

signal aw_ready, b_valid, ar_ready, r_valid : std_logic := '0';
signal r_data : std_logic_vector(31 downto 0) := (others => '0');
signal wr_en, rd_en : std_logic;

begin

-- A write is taken when address and data are both valid; a read in one cycle
wr_en <= s_axi_awvalid and s_axi_wvalid and not aw_ready and not b_valid;
rd_en <= s_axi_arvalid and not ar_ready and not r_valid;

s_axi_awready <= aw_ready;
s_axi_wready <= aw_ready;
s_axi_bvalid <= b_valid;
s_axi_bresp <= "00"; -- OKAY
s_axi_arready <= ar_ready;
s_axi_rvalid <= r_valid;
s_axi_rdata <= r_data;
s_axi_rresp <= "00"; -- OKAY

AXI: process (s_axi_aclk)
    variable n : integer;
begin
    if rising_edge(s_axi_aclk) then
        if s_axi_aresetn = '0' then
            aw_ready <= '0';
            b_valid <= '0';
            ar_ready <= '0';
            r_valid <= '0';
            values <= (others => (others => '0'));
        else
            -- Write channel: only byte 0 holds a switch value
            aw_ready <= wr_en;
            if wr_en = '1' then
                b_valid <= '1';
                n := to_integer(unsigned(s_axi_awaddr(11 downto 2)));
                if n < NUM_SWITCHES and s_axi_wstrb(0) = '1' then
                    values(n) <= s_axi_wdata(4 downto 0) and MASKS(n);
                end if;
            elsif b_valid = '1' and s_axi_bready = '1' then
                b_valid <= '0';
            end if;

            -- Read channel
            ar_ready <= rd_en;
            if rd_en = '1' then
                r_valid <= '1';
                n := to_integer(unsigned(s_axi_araddr(11 downto 2)));
                r_data <= (others => '0');
                if n < NUM_SWITCHES then
                    r_data(4 downto 0) <= values(n);
                elsif n >= 32 and n < 32 + NUM_SWITCHES then -- 0x80- settings in use
                    r_data(4 downto 0) <= state(n - 32);
                elsif n = 31 then -- 0x7C INFO
                    r_data <= x"53570000";
                    r_data(7 downto 0) <= std_logic_vector(to_unsigned(NUM_SWITCHES, 8));
                end if;
            elsif r_valid = '1' and s_axi_rready = '1' then
                r_valid <= '0';
            end if;
        end if;
    end if;
end process;

SYNC: process (s_axi_aclk)
begin
    if rising_edge(s_axi_aclk) then
        state_sync1 <= PANEL_SWITCH_STATE;
        state_s <= state_sync1;
    end if;
end process;

-- Pack the switches into PANEL_SWITCHES, and unpack PANEL_SWITCH_STATE
PACK: for i in 0 to NUM_SWITCHES - 1 generate
    PANEL_SWITCHES(first_bit(i) + WIDTHS(i) - 1 downto first_bit(i)) <= values(i)(WIDTHS(i) - 1 downto 0);
    state(i) <= std_logic_vector(resize(unsigned(state_s(first_bit(i) + WIDTHS(i) - 1 downto first_bit(i))), 5));
end generate;

end Behavioral;
