---------------------------------------------------------------------------
--    Copyright  2010 Lawrence Wilkinson lawrence@ljw.me.uk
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
--    File: ibm1050.vhd
--    Creation Date: 21:17:39 2005-04-18
--    Description:
--    1050 (Console Typewriter) attachment
--
--    Page references like "5-01A" refer to the IBM Maintenance Diagram Manual (MDM)
--    for the 360/30 R25-5103-1
--    References like "02AE6" refer to coordinate "E6" on page "5-02A"
--    Logic references like "AB3D5" refer to card "D5" in board "B3" in gate "A"
--    Gate A is the main logic gate, B is the second (optional) logic gate,
--    C is the core storage and X is the CCROS unit
--
--    Revision History:
--    Revision 1.0 2012-04-07
--    Initial release - no Tilt/Rotate to ASCII conversion on printing or handling
--			of Shift-Up or Shift-Down, also no ASCII to key-code conversion on input
--			(all this is handled inside the CPU)
--    2026-12-28
--    Second serial link (ConsoleTx/ConsoleRx) for Linux via an AXI UART Lite:
--			output goes to both links, input from both is merged
---------------------------------------------------------------------------
library IEEE;
library UNISIM;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_ARITH.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;
library logic,buses;
use logic.Gates_package.all;
use buses.Buses_package.all;
use UNISIM.vcomponents.all;
use work.all;

entity ibm1050 is
    Port (
			SerialIn : inout PCH_CONN;	-- Data lines in to CPU
			SerialOut : in RDR_CONN;	-- Data lines out of CPU
			SerialControl : in CONN_1050;	-- Control lines out of CPU
			
			-- Serial I/O
			serialInput : in Serial_Input_Lines;
			serialOutput : out Serial_Output_Lines;

			-- Second serial link (to the AXI UART Lite seen by Linux)
			-- Same format as the Pmod: 9600 baud, 8 data bits, odd parity, 1 stop
			ConsoleRx : in std_logic := '1';
			ConsoleTx : out std_logic;

			-- 50Mhz clock
			clk50 : in std_logic
			);			  
end ibm1050;

architecture FMD of ibm1050 is

signal	SerialBusUngated : STD_LOGIC_VECTOR(7 downto 0);
signal	RxDataAvailable : STD_LOGIC;
signal	TxBufferEmpty : STD_LOGIC;
signal	serialOutputByte : STD_LOGIC_VECTOR(7 downto 0);
signal	serialOutputStrobe : STD_LOGIC := '0';
signal	RxAck, PunchGate : STD_LOGIC;
signal	resetSerial : STD_LOGIC := '0';
type		printerStateType is (waitForEnable,printerReset,printerEnabled,printCharacter,waitForCharacter,waitFree,printCR,waitForCR,printLF,waitForLF);
signal	printerState : printerStateType := waitForEnable;
signal	RDR_1_CLUTCH_timer : STD_LOGIC_VECTOR(15 downto 0);
-- Two UARTs: A = Pmod JA, B = Linux (AXI UART Lite)
signal	RxDataA, RxDataB : STD_LOGIC_VECTOR(7 downto 0);
signal	RDA_A, RDA_B : STD_LOGIC;
signal	RD_A, RD_B : STD_LOGIC;
signal	TBE_A, TBE_B : STD_LOGIC;
signal	RxSel : STD_LOGIC := '0';	-- Input source being delivered: 0 = A, 1 = B

attribute mark_debug : string;
attribute keep : string;
attribute mark_debug of SerialIn : signal is "true";
attribute keep of SerialIn : signal is "true";
attribute mark_debug of SerialOut : signal is "true";
attribute keep of SerialOut : signal is "true";
attribute mark_debug of SerialControl : signal is "true";
attribute keep of SerialControl : signal is "true";
attribute mark_debug of printerState : signal is "true";
attribute keep of printerState : signal is "true";
attribute mark_debug of TxBufferEmpty : signal is "true";
attribute keep of TxBufferEmpty : signal is "true";
attribute mark_debug of serialOutputByte : signal is "true";
attribute keep of serialOutputByte : signal is "true";

begin

Printer: process (clk50)
begin
if rising_edge(clk50) then
	case printerState is
		when waitForEnable =>
			serialIn.HOME_RDR_STT_LCH <= '0'; -- Not running
			serialIn.RDR_1_CLUTCH_1050 <= '0'; -- Not ready to receive a character
			serialOutputStrobe <= '0';
			if (serialControl.HOME_RDR_START='1') then
				resetSerial <= '1';
				printerState <= printerReset;
			elsif (serialControl.CARR_RETURN_AND_LINE_FEED='1') then
				printerState <= printCR;
			end if;
		when printerReset =>
			resetSerial <= '0';
			printerState <= printerEnabled;
		when printerEnabled =>
			serialIn.HOME_RDR_STT_LCH <= '1'; -- Running
			serialIn.RDR_1_CLUTCH_1050 <= TxBufferEmpty; -- Ready to receive a character
			if (serialControl.HOME_RDR_START='0') then
				printerState <= waitForEnable;
			elsif (serialOut.RD_STROBE='1') then
				printerState <= printCharacter;
			elsif (serialControl.CARR_RETURN_AND_LINE_FEED='1') then
				printerState <= printCR;
			end if;
		when printCharacter =>
			serialIn.RDR_1_CLUTCH_1050 <= '0'; -- Not ready for another character
			serialOutputByte <= '0' & SerialOut.RDR_BITS; -- Here we could translate from TILT/ROTATE to ASCII
			serialOutputStrobe <= '1';
			printerState <= waitForCharacter;
			RDR_1_CLUTCH_TIMER <= x"9C40"; -- 9C40 = 40000 = 800us
		when waitForCharacter =>
		-- Need to wait in this state for long enough to guarantee that
		-- RDR_1_CLUTCH is still low at Y_TIME to reset ALLOW_STROBE latch
			serialOutputStrobe <= '0';
			if (serialOut.RD_STROBE='0') then
				RDR_1_CLUTCH_timer <= RDR_1_CLUTCH_timer - "0000000000000001";
				if (RDR_1_CLUTCH_timer="0000000000000000") then
					printerState <= printerEnabled;
				end if;
			end if;
		when printCR =>
			if (TxBufferEmpty='1') then
				serialOutputByte <= "00001101"; -- CR
				serialOutputStrobe <= '1';
				printerState <= waitForCR;
			end if;
		when waitForCR =>
			serialOutputStrobe <= '0';
			printerState <= printLF;
		when printLF =>
			if (TxBufferEmpty='1') then
				serialOutputByte <= "00001010"; -- LF
				serialOutputStrobe <= '1';
				printerState <= waitForLF;
			end if;
		when waitForLF =>
			serialOutputStrobe <= '0';
			if (serialControl.CARR_RETURN_AND_LINE_FEED='0') then -- Wait for CRLF to drop
				if (serialControl.HOME_RDR_START='0') then
					printerState <= waitForEnable;
				else
					printerState <= printerEnabled;
				end if;
			end if;
		when others =>
			printerState <= waitForEnable;
	end case;
end if;
end process Printer;

		-- Output goes to both ports: each character is written to both UARTs
		-- at once, and the next only when both are empty.
		-- Input from either port is merged a character at a time: when idle,
		-- RxSel picks a port with a character waiting (Pmod first), and holds
		-- it until that character has been taken (RxAck/PunchGate done).
		serial_port : entity RS232RefComp port map(
				RST => '0',	--Master Reset
				CLK => clk50,
				-- Rx (PCH)
		    	RXD => SerialInput.serialRx,
				RDA => RDA_A,	-- Rx data available
				PE => open,		-- Parity Error Flag
				FE => open,		-- Frame Error Flag
				OE => open,		-- Overwrite Error Flag
				DBOUT => RxDataA,	-- Rx data
				RD => RD_A,		-- Read strobe
				-- Tx (RDR)
				TXD => serialOutput.serialTx,
				TBE => TBE_A,	-- Tx buffer empty
				DBIN => serialOutputByte,	-- Tx data
				WR => serialOutputStrobe		-- Write Strobe
				);

		linux_port : entity RS232RefComp port map(
				RST => '0',
				CLK => clk50,
		    	RXD => ConsoleRx,
				RDA => RDA_B,
				PE => open,
				FE => open,
				OE => open,
				DBOUT => RxDataB,
				RD => RD_B,
				TXD => ConsoleTx,
				TBE => TBE_B,
				DBIN => serialOutputByte,
				WR => serialOutputStrobe
				);

		TxBufferEmpty <= TBE_A and TBE_B;

		RxSelect: process (clk50)
		begin
			if rising_edge(clk50) then
				if RxDataAvailable='0' and RxAck='0' and PunchGate='0' then
					if RDA_A='1' then
						RxSel <= '0';
					elsif RDA_B='1' then
						RxSel <= '1';
					end if;
				end if;
			end if;
		end process RxSelect;

		RxDataAvailable <= RDA_A when RxSel='0' else RDA_B;
		SerialBusUngated <= RxDataA when RxSel='0' else RxDataB;
		RD_A <= RxAck and not RxSel;
		RD_B <= RxAck and RxSel;
		-- Make incoming data 0 when nothing is available
		SerialIn.PCH_BITS <= SerialBusUngated(6 downto 0) when PunchGate='1' else "0000000";
		PunchStrobeSS : logic.Gates_package.SS port map (clk=>clk50, count=>2500, D=>RxDataAvailable, Q=>RxAck); -- 50us or so
		SerialIn.PCH_1_CLUTCH_1050 <= RxAck and serialControl.PROCEED;
		PunchGateSS : logic.Gates_package.SS port map (clk=>clk50, count=>3000, D=>RxDataAvailable, Q=>PunchGate); -- A bit more than 50us so Read Interlock is reset after PCH_1_CLUTCH drops

		SerialIn.CPU_CONNECTED <= '1'; -- 1050 always on-line
		SerialIn.HOME_OUTPUT_DEV_RDY <= '1'; -- Printer always ready
		SerialIn.RDR_2_READY <= '0';
		SerialIn.REQ_KEY <= '0';
		
		SerialOutput.RTS <= '1';
		SerialOutput.DTR <= '1';

end FMD;
