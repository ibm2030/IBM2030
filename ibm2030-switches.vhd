---------------------------------------------------------------------------
--    Copyright � 2010 Lawrence Wilkinson lawrence@ljw.me.uk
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
--    File: ibm2030-switches.vhd
--    Creation Date: 21:49:37 20/01/2010
--    Description:
--    360/30 Front Panel switch handling
--    Some switches are provided by the pushbuttons and sliders on the S3BOARD
--    Rotary switches are connected externally with a mixture of scanning and
--    discrete inputs.  In all cases the "Process" position is not connected so
--    omitting the switches entirely allows the system to run normally.
--    Page references like "5-01A" refer to the IBM Maintenance Diagram Manual (MDM)
--    for the 360/30 R25-5103-1
--    References like "02AE6" refer to coordinate "E6" on page "5-02A"
--    Logic references like "AB3D5" refer to card "D5" in board "B3" in gate "A"
--    Gate A is the main logic gate, B is the second (optional) logic gate,
--    C is the core storage and X is the CCROS unit
--
--    Revision History:
--    Revision 1.0 2010-07-09
--        Initial Release
--    Revision 1.01 2010-07-20
--        [LJW] Add Switch connection information, no functional change
--    
--
-- Func            Port         Pin Conn A2      A       B       C       D       E       F       G       H       J       AC      E'      ROS     Rate    Check
--                 Ground                1       -       -       -       -       -       -       -       -       -       -       -       -       -       -
--                 +5V                   2       -       -       -       -       -       -       -       -       -       -       -       -       -       -
--                 +3.3V        Vcco     3       -       -       -       -       -       -       -       -       -       -       C       C       C       C
-- Hex0            pa_io1       E6       4       *       *       *       *       *       *       *       *       *       #       -       -       -       -
-- Hex1            pa_io2       D5       5       *       *       *       *       *       *       *       *       *       #       -       -       -       -
-- Hex2            pa_io3       C5       6       *       *       *       *       *       *       *       *       *       #       -       -       -       -
-- Hex3            pa_io4       D6       7       *       *       *       *       *       *       *       *       *       #       -       -       -       -
-- ScanA           pa_io5       C6       8       S       -       -       -       -       -       -       -       -       -       -       -       -       -
-- ScanB           pa_io6       E7       9       -       S       -       -       -       -       -       -       -       -       -       -       -       -
-- ScanC           pa_io7       C7       10      -       -       S       -       -       -       -       -       -       -       -       -       -       -
-- ScanD           pa_io8       D7       11      -       -       -       S       -       -       -       -       -       -       -       -       -       -
-- ScanE           pa_io9       C8       12      -       -       -       -       S       -       -       -       -       -       -       -       -       -
-- ScanF           pa_io10      D8       13      -       -       -       -       -       S       -       -       -       -       -       -       -       -
-- ScanG           pa_io11      C9       14      -       -       -       -       -       -       S       -       -       -       -       -       -       -
-- ScanH           pa_io12      D10      15      -       -       -       -       -       -       -       S       -       -       -       -       -       -
-- ScanJ           pa_io13      A3       16      -       -       -       -       -       -       -       -       S       -       -       -       -       -
-- ScanAC          pa_io14      B4       17      -       -       -       -       -       -       -       -       -       S       -       -       -       -
-- E_Inner         pa_io15      A4       18      -       -       -       -       -       -       -       -       -       -       *       -       -       -
-- E_Outer         pa_io16      B5       19      -       -       -       -       -       -       -       -       -       -       *       -       -       -
-- ROS InhCFStop   pa_io17      A5       20      -       -       -       -       -       -       -       -       -       -       -       *       -       -
-- ROS Scan        pa_io18      B6       21      -       -       -       -       -       -       -       -       -       -       -       *       -       -
-- Rate_InstrStep  ma2_db0      B7       22      -       -       -       -       -       -       -       -       -       -       -       -       *       -
-- Rate_SingleCyc  ma2_db1      A7       23      -       -       -       -       -       -       -       -       -       -       -       -       *       -
-- Check_Diag      ma2_db2      B8       24      -       -       -       -       -       -       -       -       -       -       -       -       -       *
-- Check_Disable   ma2_db3      A8       25      -       -       -       -       -       -       -       -       -       -       -       -       -       *
-- Check_Stop      ma2_db4      A9       26      -       -       -       -       -       -       -       -       -       -       -       -       -       *
-- Check_Restart   ma2_db5      B10      27      -       -       -       -       -       -       -       -       -       -       -       -       -       *
-- 
-- * = Hex0,1,2,3 inputs have diodes from each of the 9 hex-encoded switches A-J (A to switch, K to FPGA, total 36 diodes)
-- # = The Address Compare switch (AC) is 10-position, unencoded, with diodes to perform the 0-9 encoding (total 15 diodes)
-- S = Scan output to switch common (one output at a time goes high to scan)
-- C = Common connection for non-scanned switches
-- Switch E' is the selector switch which is part of switch E and selects the inner, middle or outer rings
-- The "Proc" positions of the ROS, Rate and Check switches are not connected - if no switches are present then these 3 and the AC switch default to "Proc"
-- The "Middle" position of the E selector switch is not connected - the default is therefore the MS/LS ring
-- Pulldowns are provided by the FPGA input
-- 
-- Most of the remaining switches are connected to the on-board pushbuttons and slide switches:
--    Reset
--    Start
--    Stop
--    Load
--    Lamp Test
--    ROAR Reset
--    Display
--    Store
--    Check Reset
--    Set IC
--    Interrupt
--    Fast/Slow clock control
-- Two switches are not used:
--    Power Off
--    Timer Interrupt
-- 
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_ARITH.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;
library logic,buses;
use logic.Gates_package.all;
use buses.Buses_package.all;

---- Uncomment the following library declaration if instantiating
---- any Xilinx primitives in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity switches is
    Port ( -- Raw switch inputs: (These can be modified to suit the board being used)
           pb : in std_logic_vector(5 downto 0); -- On-board pushbuttons
           sw : in std_logic_vector(3 downto 0); -- On-board slide switches
			  
		  -- Scanned switch inputs - MAX7318 connections
		  SCL : out STD_LOGIC;
		  SDA : inout STD_LOGIC;

           -- Other inputs
          clk50M : in STD_LOGIC; -- 50MHz
		  status_lamps : in STD_LOGIC_VECTOR(4 downto 0);

          -- Conditioned switch outputs:
          SwA,SwB,SwC,SwD,SwF,SwG,SwH,SwJ : out STD_LOGIC_VECTOR(3 downto 0);
          SwAP,SwBP,SwCP,SwDP,SwFP,SwGP,SwHP,SwJP : out STD_LOGIC;
          SwE : out E_SW_BUS_Type;
          Sw_PowerOff, Sw_Interrupt, Sw_Load : out STD_LOGIC; -- Right-hand pushbuttons
          Sw_SystemReset, Sw_RoarReset, Sw_Start, Sw_SetIC, Sw_CheckReset,
          Sw_Stop, Sw_IntTmr, Sw_Store, Sw_LampTest, Sw_Display : out STD_LOGIC; -- Left-hand pushbuttons
          Sw_Proc_Inh_CF_Stop, Sw_Proc_Proc, Sw_Proc_Scan : out STD_LOGIC; -- ROS Control
          Sw_Rate_Single_Cycle, Sw_Rate_Instruction_Step, Sw_Rate_Process : out STD_LOGIC; -- Rate
          Sw_Chk_Chk_Restart, Sw_Chk_Diagnostic, Sw_Chk_Stop, Sw_Chk_Process, Sw_Chk_Disable : out STD_LOGIC; -- Check Control
          Sw_ROAR_RESTT,Sw_ROAR_RESTT_WITHOUT_RST,Sw_EARLY_ROAR_STOP,Sw_ROAR_STOP, Sw_ROAR_RESTT_STOR_BYPASS,
          Sw_ROAR_SYNC,Sw_ADDR_COMP_PROC,Sw_SAR_DLYD_STOP,Sw_SAR_STOP,Sw_SAR_RESTART : out STD_LOGIC; -- Address Compare

		  -- External switch inputs, for example from the Processor System through
		  -- panel_switch_regs. Each is ORed with the same switch from the MAX7318
		  -- scan, so an input that is missing (left open) or zero has no effect.
		  -- The encoded switches use 0 for the Process (or default) position:
		  --   Ext_SwE   0 MS, 1 LS, 2-14 inner ring I J U V L T D R S G H FI FT,
		  --             15-26 outer ring GS GT GUV/GCD HS HT HUV/HCD Q C F TT TI JI
		  --   Ext_Rate  0 Process, 1 Instruction Step, 2 Single Cycle
		  --   Ext_Chk   0 Process, 1 Diagnostic, 2 Disable, 3 Stop, 4 Restart
		  --   Ext_AC    0 Process, 1-9 as Sw_SAR_DLYD_STOP .. Sw_ROAR_SYNC below
		  --   Ext_Proc  0 Process, 1 Inhibit CF Stop, 2 ROS Scan
		  -- They need not be synchronous to clk50M.
		  Ext_PowerOff, Ext_Interrupt, Ext_Start, Ext_SetIC, Ext_CheckReset,
		  Ext_Stop, Ext_IntTmr, Ext_Store, Ext_LampTest, Ext_Display,
		  Ext_Load, Ext_SystemReset, Ext_RoarReset : in STD_LOGIC := '0';
		  Ext_SwA, Ext_SwB, Ext_SwC, Ext_SwD,
		  Ext_SwF, Ext_SwG, Ext_SwH, Ext_SwJ : in STD_LOGIC_VECTOR(3 downto 0) := "0000";
		  Ext_SwE : in STD_LOGIC_VECTOR(4 downto 0) := "00000";
		  Ext_Rate : in STD_LOGIC_VECTOR(1 downto 0) := "00";
		  Ext_Chk : in STD_LOGIC_VECTOR(2 downto 0) := "000";
		  Ext_AC : in STD_LOGIC_VECTOR(3 downto 0) := "0000";
		  Ext_Proc : in STD_LOGIC_VECTOR(1 downto 0) := "00";

		  -- The settings in use: each switch after the panel scan, the board
		  -- pushbuttons and slide switches, the external input and the debounce.
		  -- Packed as the Ext_ inputs (see ibm2030.vhd PANEL_SWITCHES), in the
		  -- same codes, so panel_switch_regs can report them to the PS.
		  Sw_State : out STD_LOGIC_VECTOR(60 downto 0);

		  -- 1kHz clock signal
	      Clock1ms : in STD_LOGIC;
				
          -- 50Hz Timer signal
          Timer : out STD_LOGIC
          );
end switches;

architecture Behavioral of switches is

attribute PULLTYPE: string;
attribute PULLTYPE of SDA : signal is "PULLDOWN";

subtype debounce is std_logic_vector(0 to 3);
signal scan : std_logic_vector(3 downto 0) := "0000";
signal counter : std_logic_vector(14 downto 0) := (others=>'0');
-- signal counter1k : std_logic_vector(15 downto 0) := (others=>'0');
signal timerCounter : std_logic_vector(5 downto 0) := (others=>'0');
signal SwE_raw : std_logic_vector(3 downto 0) := "0000";
signal SwE_scanned, SwE_combined : std_logic_vector(4 downto 0); -- E switch code, see Ext_SwE
signal SwAC,SwAC_combined : std_logic_vector(3 downto 0) := "0000"; -- Address Compare switch
signal Parity_in : std_logic;
signal RawSw_powerOff, RawSw_SystemReset, RawSw_Start, RawSw_Load, RawSw_Stop, RawSw_LampTest, RawSw_SingleCycle, RawSw_SingleInstr : std_logic;
-- signal RawSw_Interrupt, RawSw_Load, RawSw_SystemReset, RawSw_RoarReset, RawSw_Start,
-- 		RawSw_SetIC, RawSw_CheckReset, RawSw_Stop, RawSw_IntTmr, RawSw_Store, 
-- 		RawSw_Display : STD_LOGIC; -- Right-hand pushbuttons

signal debouncePowerOff, debounceInterrupt, debounceLoad,
		debounceSystemReset, debounceRoarReset, debounceStart, debounceSetIC, debounceCheckReset,
		debounceStop, debounceIntTmr, debounceStore, debounceLampTest, debounceDisplay : debounce;
signal timerOut : std_logic := '0';

-- Debounced pushbuttons (the Sw_ outputs)
signal sSw_PowerOff, sSw_Interrupt, sSw_Load, sSw_SystemReset, sSw_RoarReset,
	sSw_Start, sSw_SetIC, sSw_CheckReset, sSw_Stop, sSw_IntTmr, sSw_Store,
	sSw_LampTest, sSw_Display : std_logic := '0';
signal Rate_used : std_logic_vector(1 downto 0); -- Rate after the slide switch overrides
-- signal sClock1ms : std_logic := '0';

signal max7318_switches : std_logic_vector(0 to 63) := (others => '0');

-- Scanned hex rotary switches, before the external inputs are ORed in
signal scanA,scanB,scanC,scanD,scanF,scanG,scanH,scanJ : std_logic_vector(3 downto 0) := "0000";
signal combA,combB,combC,combD,combF,combG,combH,combJ : std_logic_vector(3 downto 0);
signal Rate_combined, Proc_combined : std_logic_vector(1 downto 0);
signal Chk_scanned, Chk_combined : std_logic_vector(2 downto 0);

-- External inputs, packed and synchronised to clk50M
signal ext_in, ext_sync1, ext_s : std_logic_vector(60 downto 0) := (others => '0');
attribute ASYNC_REG : string;
attribute ASYNC_REG of ext_sync1 : signal is "TRUE";
attribute ASYNC_REG of ext_s : signal is "TRUE";
alias extPowerOff : std_logic is ext_s(0);
alias extInterrupt : std_logic is ext_s(1);
alias extStart : std_logic is ext_s(2);
alias extSetIC : std_logic is ext_s(3);
alias extCheckReset : std_logic is ext_s(4);
alias extStop : std_logic is ext_s(5);
alias extIntTmr : std_logic is ext_s(6);
alias extStore : std_logic is ext_s(7);
alias extLampTest : std_logic is ext_s(8);
alias extDisplay : std_logic is ext_s(9);
alias extA : std_logic_vector(3 downto 0) is ext_s(13 downto 10);
alias extB : std_logic_vector(3 downto 0) is ext_s(17 downto 14);
alias extC : std_logic_vector(3 downto 0) is ext_s(21 downto 18);
alias extD : std_logic_vector(3 downto 0) is ext_s(25 downto 22);
alias extE : std_logic_vector(4 downto 0) is ext_s(30 downto 26);
alias extF : std_logic_vector(3 downto 0) is ext_s(34 downto 31);
alias extG : std_logic_vector(3 downto 0) is ext_s(38 downto 35);
alias extH : std_logic_vector(3 downto 0) is ext_s(42 downto 39);
alias extJ : std_logic_vector(3 downto 0) is ext_s(46 downto 43);
alias extRate : std_logic_vector(1 downto 0) is ext_s(48 downto 47);
alias extChk : std_logic_vector(2 downto 0) is ext_s(51 downto 49);
alias extAC : std_logic_vector(3 downto 0) is ext_s(55 downto 52);
alias extProc : std_logic_vector(1 downto 0) is ext_s(57 downto 56);
alias extLoad : std_logic is ext_s(58);
alias extSystemReset : std_logic is ext_s(59);
alias extRoarReset : std_logic is ext_s(60);

attribute mark_debug : string;
attribute mark_debug of RawSw_LampTest : signal is "true";
attribute mark_debug of Sw_LampTest : signal is "true";
attribute mark_debug of Sw_Start : signal is "true";
attribute mark_debug of Sw_Load : signal is "true";
attribute mark_debug of Sw_Interrupt : signal is "true";
attribute mark_debug of Sw_Stop : signal is "true";
attribute mark_debug of Sw_CheckReset : signal is "true";
attribute mark_debug of Sw_Store : signal is "true";
attribute mark_debug of Sw_Display : signal is "true";
attribute mark_debug of SwA,SwB,SwC,SwD : signal is "true";
attribute mark_debug of SwF,SwG,SwH,SwJ : signal is "true";
attribute mark_debug of SwE,SwE_combined : signal is "true";

constant divider : std_logic_vector(14 downto 0) := "100111000100000"; -- 20,000 gives 2.5kHz
constant divider2000 : std_logic_vector(14 downto 0) := "110000110101000"; -- 25,000 gives 2kHz
constant sample  : std_logic_vector(14 downto 0) := "100111000011110"; -- 19,999
constant divider100 : std_logic_vector(4 downto 0) := "01010"; --- 10 converts 1kHz to 100Hz for timer
begin

max7318 : entity work.panel_switches port map (
	clk => clk50M,
	SCL => SCL,
	SDA => SDA,
	LEDs => status_lamps,
	Switches => max7318_switches	-- If the MAX7318 is not present, this vector should be all zero
	);

-- Parity_in <= EvenParity(Hex_in);

-- External inputs: pack (in the order of the aliases above) and synchronise
ext_in <= Ext_RoarReset & Ext_SystemReset & Ext_Load & Ext_Proc & Ext_AC & Ext_Chk & Ext_Rate & Ext_SwJ & Ext_SwH & Ext_SwG & Ext_SwF &
	Ext_SwE & Ext_SwD & Ext_SwC & Ext_SwB & Ext_SwA &
	Ext_Display & Ext_LampTest & Ext_Store & Ext_IntTmr & Ext_Stop &
	Ext_CheckReset & Ext_SetIC & Ext_Start & Ext_Interrupt & Ext_PowerOff;
ext_sync: process(clk50M)
	begin
	if (rising_edge(clk50M)) then
		ext_sync1 <= ext_in;
		ext_s <= ext_sync1;
	end if;
	end process;

-- Debounced pushbuttons
Sw_PowerOff <= sSw_PowerOff;
Sw_Interrupt <= sSw_Interrupt;
Sw_Load <= sSw_Load;
Sw_SystemReset <= sSw_SystemReset;
Sw_RoarReset <= sSw_RoarReset;
Sw_Start <= sSw_Start;
Sw_SetIC <= sSw_SetIC;
Sw_CheckReset <= sSw_CheckReset;
Sw_Stop <= sSw_Stop;
Sw_IntTmr <= sSw_IntTmr;
Sw_Store <= sSw_Store;
Sw_LampTest <= sSw_LampTest;
Sw_Display <= sSw_Display;

-- The settings in use, packed as ext_in
Sw_State <= sSw_RoarReset & sSw_SystemReset & sSw_Load & Proc_combined & SwAC_combined &
	Chk_combined & Rate_used & combJ & combH & combG & combF & SwE_combined &
	combD & combC & combB & combA &
	sSw_Display & sSw_LampTest & sSw_Store & sSw_IntTmr & sSw_Stop &
	sSw_CheckReset & sSw_SetIC & sSw_Start & sSw_Interrupt & sSw_PowerOff;

-- Hex rotary switches: scanned value ORed with the external input
combA <= scanA or extA; SwA <= combA; SwAP <= EvenParity(combA);
combB <= scanB or extB; SwB <= combB; SwBP <= EvenParity(combB);
combC <= scanC or extC; SwC <= combC; SwCP <= EvenParity(combC);
combD <= scanD or extD; SwD <= combD; SwDP <= EvenParity(combD);
combF <= scanF or extF; SwF <= combF; SwFP <= EvenParity(combF);
combG <= scanG or extG; SwG <= combG; SwGP <= EvenParity(combG);
combH <= scanH or extH; SwH <= combH; SwHP <= EvenParity(combH);
combJ <= scanJ or extJ; SwJ <= combJ; SwJP <= EvenParity(combJ);

scan_counter: process(clk50M)
	begin
	if (rising_edge(clk50M)) then
		if counter=sample then
			if scan="0000" then scanA <= max7318_switches(12 to 15); end if;
			if scan="0001" then scanB <= max7318_switches(16 to 19); end if;
			if scan="0010" then scanC <= max7318_switches(20 to 23); end if;
			if scan="0011" then scanD <= max7318_switches(24 to 27); end if;
			if scan="0100" then SwE_raw <= max7318_switches(36 to 39); end if;
			if scan="0101" then scanF <= max7318_switches(28 to 31); end if;
			if scan="0110" then scanG <= max7318_switches(40 to 43); end if;
			if scan="0111" then scanH <= max7318_switches(44 to 47); end if;
			if scan="1000" then scanJ <= max7318_switches(48 to 51); end if;
			if scan="1001" then SwAC <= max7318_switches(4 to 7); end if;
		end if;
		if counter=divider then
			counter<=(others=>'0');
			if scan="1001" then
				scan <= "0000";
			else
				scan <= scan + 1;
			end if;
			debouncePowerOff <= debouncePowerOff(1 to 3) & (rawSw_PowerOff or extPowerOff);
			debounceInterrupt <= debounceInterrupt(1 to 3) & (max7318_switches(53) or extInterrupt);
			debounceLoad <= debounceLoad(1 to 3) & (max7318_switches(52) or rawSw_Load or extLoad);
			debounceSystemReset <= debounceSystemReset(1 to 3) & (max7318_switches(63) or rawSw_SystemReset or extSystemReset);
			debounceRoarReset <= debounceRoarReset(1 to 3) & (max7318_switches(61) or extRoarReset);
			debounceStart <= debounceStart(1 to 3) & (max7318_switches(56) or rawSw_Start or extStart);
			debounceSetIC <= debounceSetIC(1 to 3) & (max7318_switches(60) or extSetIC);
			debounceCheckReset <= debounceCheckReset(1 to 3) & (max7318_switches(58) or extCheckReset);
			debounceStop <= debounceStop(1 to 3) & (max7318_switches(55) or rawSw_Stop or extStop);
			debounceIntTmr <= debounceIntTmr(1 to 3) & (max7318_switches(62) or extIntTmr);
			debounceStore <= debounceStore(1 to 3) & (max7318_switches(59) or extStore);
			debounceLampTest <= debounceLampTest(1 to 3) & (max7318_switches(57) or RawSw_LampTest or extLampTest);
			debounceDisplay <= debounceDisplay(1 to 3) & (max7318_switches(54) or extDisplay);
			if (debouncePowerOff = "0000") then sSw_PowerOff <= '0'; else if (debouncePowerOff = "1111") then sSw_PowerOff <= '1';	end if;	end if;
			if (debounceInterrupt = "0000") then sSw_Interrupt <= '0'; else if (debounceInterrupt = "1111") then sSw_Interrupt <= '1';	end if;	end if;
			if (debounceLoad = "0000") then sSw_Load  <= '0'; else if (debounceLoad = "1111") then sSw_Load  <= '1';	end if;	end if;
			if (debounceSystemReset = "0000") then sSw_SystemReset <= '0'; else if (debounceSystemReset = "1111") then sSw_SystemReset <= '1';	end if;	end if;
			if (debounceRoarReset = "0000") then sSw_RoarReset <= '0'; else if (debounceRoarReset = "1111") then sSw_RoarReset <= '1';	end if;	end if;
			if (debounceStart = "0000") then sSw_Start <= '0'; else if (debounceStart = "1111") then sSw_Start <= '1';	end if;	end if;
			if (debounceSetIC = "0000") then sSw_SetIC <= '0'; else if (debounceSetIC = "1111") then sSw_SetIC <= '1';	end if;	end if;
			if (debounceCheckReset = "0000") then sSw_CheckReset <= '0'; else if (debounceCheckReset = "1111") then sSw_CheckReset <= '1';	end if;	end if;
			if (debounceStop = "0000") then sSw_Stop <= '0'; else if (debounceStop = "1111") then sSw_Stop <= '1';	end if;	end if;
			if (debounceIntTmr = "0000") then sSw_IntTmr <= '0'; else if (debounceIntTmr = "1111") then sSw_IntTmr <= '1';	end if;	end if;
			if (debounceStore = "0000") then sSw_Store <= '0'; else if (debounceStore = "1111") then sSw_Store <= '1';	end if;	end if;
			if (debounceLampTest = "0000") then sSw_LampTest <= '0'; else if (debounceLampTest = "1111") then sSw_LampTest <= '1';	end if;	end if;
			if (debounceDisplay = "0000") then sSw_Display <= '0'; else if (debounceDisplay = "1111") then sSw_Display <= '1';	end if;	end if;

			if (timerCounter = divider100) then
				timerOut <= not timerOut;
				Timer <= timerOut;
				timerCounter <= (others=>'0');
			else
				timerCounter <= timerCounter + 1;
			end if;
		else
			counter <= counter + 1;
		end if;
	end if;
	end process;

--Clock1kHz : process(clk50)
--	begin
--		if (rising_edge(clk50)) then
--			if counter1k = divider2000 then
--				counter1k <= (others => '0');
--				sClock1ms <= not sClock1ms;
--			else
--				counter1k <= counter1k + 1;
--			end if;
--		end if;
--	end process;
--Clock1ms <= sClock1ms;

-- E switch: the scanned position (36-39) and ring (34 inner, 35 outer, neither
-- = middle) as a code (see Ext_SwE), ORed with the external input. A position
-- that does not exist on its ring gives 31, which selects nothing.
SwE_scanned <=
	"00000" + max7318_switches(36 to 39) + 2 when max7318_switches(34)='1' and max7318_switches(36 to 39) <= "1100" else
	"00000" + max7318_switches(36 to 39) + 15 when max7318_switches(34)='0' and max7318_switches(35)='1' and max7318_switches(36 to 39) <= "1011" else
	"00000" + max7318_switches(36 to 39) when max7318_switches(34)='0' and max7318_switches(35)='0' and max7318_switches(36 to 39) <= "0001" else
	"11111";
SwE_combined <= SwE_scanned or extE;
	-- Mid ring
SwE.MS_SEL <= '1' when SwE_combined=0 else '0';
SwE.LS_SEL <= '1' when SwE_combined=1 else '0';
	-- Inner ring
SwE.I_SEL <= '1' when SwE_combined=2 else '0';
SwE.J_SEL <= '1' when SwE_combined=3 else '0';
SwE.U_SEL <= '1' when SwE_combined=4 else '0';
SwE.V_SEL <= '1' when SwE_combined=5 else '0';
SwE.L_SEL <= '1' when SwE_combined=6 else '0';
SwE.T_SEL <= '1' when SwE_combined=7 else '0';
SwE.D_SEL <= '1' when SwE_combined=8 else '0';
SwE.R_SEL <= '1' when SwE_combined=9 else '0';
SwE.S_SEL <= '1' when SwE_combined=10 else '0';
SwE.G_SEL <= '1' when SwE_combined=11 else '0';
SwE.H_SEL <= '1' when SwE_combined=12 else '0';
SwE.FI_SEL <= '1' when SwE_combined=13 else '0';
SwE.FT_SEL <= '1' when SwE_combined=14 else '0';
	-- Outer ring
SwE.E_SEL_SW_GS <= '1' when SwE_combined=15 else '0';
SwE.E_SEL_SW_GT <= '1' when SwE_combined=16 else '0';
SwE.E_SEL_SW_GUV_GCD <= '1' when SwE_combined=17 else '0';
SwE.E_SEL_SW_HS <= '1' when SwE_combined=18 else '0';
SwE.E_SEL_SW_HT <= '1' when SwE_combined=19 else '0';
SwE.E_SEL_SW_HUV_HCD <= '1' when SwE_combined=20 else '0';
SwE.Q_SEL <= '1' when SwE_combined=21 else '0';
SwE.C_SEL <= '1' when SwE_combined=22 else '0';
SwE.F_SEL <= '1' when SwE_combined=23 else '0';
SwE.TT_SEL <= '1' when SwE_combined=24 else '0';
SwE.TI_SEL <= '1' when SwE_combined=25 else '0';
SwE.JI_SEL <= '1' when SwE_combined=26 else '0';

-- SwE.IJ_SEL <= '1' when (SwE_raw="0000" or SwE_raw="0001") and SW_E_INNER='1' and USE_MAN_DECODER_PWR='1' else '0'; -- AC1G6,AC1D2
-- SwE.UV_SEL <= '1' when (SwE_raw="0010" or SwE_raw="0011") and SW_E_INNER='1' and USE_MAN_DECODER_PWR='1' else '0'; -- AC1G6,AC1D2

-- Address Compare
SwAC_combined <= SwAC or max7318_switches(4 to 7) or extAC;
Sw_ADDR_COMP_PROC <= '1' when SwAC_combined="0000" else '0';
Sw_SAR_DLYD_STOP <= '1' when SwAC_combined="0001" else '0';
Sw_SAR_STOP <= '1' when SwAC_combined="0010" else '0';
Sw_SAR_RESTART <= '1' when SwAC_combined="0011" else '0';
Sw_ROAR_RESTT_STOR_BYPASS <= '1' when SwAC_combined="0100" else '0';
Sw_ROAR_RESTT <= '1' when SwAC_combined="0101" else '0';
Sw_ROAR_RESTT_WITHOUT_RST <= '1' when SwAC_combined="0110" else '0';
Sw_EARLY_ROAR_STOP <= '1' when SwAC_combined="0111" else '0';
Sw_ROAR_STOP <= '1' when SwAC_combined="1000" else '0';
Sw_ROAR_SYNC <= '1' when SwAC_combined="1001" else '0';

-- ROS Control: bit 0 Inhibit CF Stop, bit 1 ROS Scan (see Ext_Proc)
Proc_combined <= max7318_switches(1) & max7318_switches(0) or extProc;
Sw_Proc_Inh_CF_Stop <= Proc_combined(0);
Sw_Proc_Proc <= '1' when Proc_combined="00" else '0';
Sw_Proc_Scan <= Proc_combined(1);

-- Rate: bit 0 Instruction Step, bit 1 Single Cycle (see Ext_Rate)
-- RawSw_SingleCycle overrides to Single_Cycle
-- RawSw_SingleInstr overrides to Instruction_Step (unless Single_Cycle)
Rate_combined <= max7318_switches(3) & max7318_switches(2) or extRate;
Sw_Rate_Single_Cycle <= '1' when Rate_combined(1)='1' or RawSw_SingleCycle='1' else '0';
Sw_Rate_Process <= '1' when Rate_combined="00" and RawSw_SingleCycle='0' and RawSw_SingleInstr='0' else '0';
Sw_Rate_Instruction_Step <= '1' when (Rate_combined(0)='1' or RawSw_SingleInstr='1') and Rate_combined(1)='0' and RawSw_SingleCycle='0' else '0';
Rate_used <= "10" when Rate_combined(1)='1' or RawSw_SingleCycle='1' else
	"01" when Rate_combined(0)='1' or RawSw_SingleInstr='1' else
	"00";

-- Check Control: the scanned position (8 Diagnostic, 9 Disable, 10 Stop,
-- 11 Restart) as a code (see Ext_Chk), ORed with the external input
Chk_scanned <= "001" when max7318_switches(8)='1' else
	"010" when max7318_switches(9)='1' else
	"011" when max7318_switches(10)='1' else
	"100" when max7318_switches(11)='1' else
	"000";
Chk_combined <= Chk_scanned or extChk;
Sw_Chk_Process <= '1' when Chk_combined="000" else '0';
Sw_Chk_Diagnostic <= '1' when Chk_combined="001" else '0';
Sw_Chk_Disable <= '1' when Chk_combined="010" else '0';
Sw_Chk_Stop <= '1' when Chk_combined="011" else '0';
Sw_Chk_Chk_Restart <= '1' when Chk_combined="100" else '0';

-- Unimplemented switches
RawSw_PowerOff <= '0';

-- Pushbuttons
RawSw_SystemReset <= pb(0);
RawSw_Start <= pb(1);
RawSw_Load <= pb(2);
RawSw_Stop <= pb(3);
-- RawSw_CheckReset <= pb(4);

-- Slide switches
-- RawSw_IntTmr <= sw(0);
-- RawSw_Display <= sw(1);
-- RawSw_Store <= sw(2);
-- RawSw_Interrupt <= sw(3);
-- RawSw_RoarReset <= sw(4);
-- RawSw_SetIC <= sw(5);
-- RawSw_CheckReset <= sw(6);
RawSw_LampTest <= sw(0);
RawSw_SingleCycle <= sw(1); -- 1 is override
RawSw_SingleInstr <= sw(2); -- 1 is override

end behavioral;

