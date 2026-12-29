# An IBM System/360 Model 30 in VHDL, modified for the Zynq SoC.

Lawrence Wilkinson lawrence@ljw.me.uk http://www.ljw.me.uk/ibm360

THIS IS A WORK IN PROGRESS

There are four main components to this release:
- VHDL for the CPU (with 64k storage) and Multiplexer channel
- The microcode image (4k x 55)
- The I/O support devices (Block Diagram)
- The processor configuration

I am not claiming copyright to the microcode image - this is based on IBM manuals from 1964-1965 which may or may not be copyrighted themselves.

The VHDL is based on the IBM Maintenance Diagram Manual (MDM), which can be found on Bitsavers.

As supplied, the compiled system is suitable for a Digilent Zybo Z7-20 board, see https://store.digilentinc.com/zybo-z7-zynq-7000-arm-fpga-soc-development-board/
It uses the following I/O:
- VGA output via Digilent VGA adapter on JC/JD
- Serial console output via Digilent RS232 adapter on JA, 9600 baud, 8 data bits, odd parity, 1 stop bit
 - TX (K16)
 - RX (K14)
 - The same console is also /dev/ttyUL0 on Linux (see "1050 console" below)
- HDMI output
- SPI output for Front Panel LEDs
 - CLK (V8)
 - LOAD (W8)
 - DIN (U7)
- SPI input for Front Panel Switches
 - SCL (V12)
 - SDA (W16)
- Parallel I/O for a subset of the switches and LEDs
 - BTN0 (K18) Reset
 - BTN1 (P16) Start
 - BTN2 (K19) Load
 - BTN3 (Y16) Stop
 - SW0 (G15) Lamp Test
 - SW1 (P15) Single Cycle
 - SW2 (W13) Single Instruction
 - SW3 (T16)
 - LD0 (M14) MAN
 - LD1 (M15) WAIT
 - LD2 (G14) TEST
 - LD3 (D18) LOAD

If using an alternative board, it may be sufficient to modify the UCF file to reallocate inputs and outputs

These files can be compiled using Xilinx Vivado v2026.2 (and presumably later versions.)

Building the SD card (Zybo Z7-20, Linux boot)
---------------------------------------------

These steps take a modified VHDL design through to a bootable SD card. They were last used with Vivado/Vitis 2026.2 and AMD EDF release `amd-edf-rel-v26.11` (Yocto Wrynose).
EDF, the AMD Embedded Development Framework, replaced PetaLinux, which ended with release 2025.2. EDF is AMD's Yocto Project layers without the `petalinux-*` commands.
The PetaLinux project configuration that was used before EDF is in the git history: the `petalinux/` directory up to commit `b1a03d2`.
AMD documentation for EDF and Yocto:
* [AMD EDF Documentation](https://edf.docs.amd.com/en/latest/): start here; the overview is [AMD Embedded Development Framework (EDF)](https://edf.docs.amd.com/en/latest/amd-embedded-development-framework-edf.html)
* [PetaLinux to EDF Migration Guide](https://edf.docs.amd.com/en/latest/petalinux-to-edf-migration-guide.html)
* [Yocto Project](https://edf.docs.amd.com/en/latest/yocto/index.html) section, including [Setting Up the Yocto Environment](https://edf.docs.amd.com/en/latest/yocto/setting-up-the-yocto-environment.html) and [Creating a Minimal Yocto Project Configuration](https://edf.docs.amd.com/en/latest/yocto/minimal-yocto-project-configuration.html)
* [Custom Hardware Development](https://edf.docs.amd.com/en/latest/hwdev/custom-hardware-development.html): EDF on a board of your own design, from a Vivado `.xsa`
* [Using the SHEL Flow to create a Yocto Project machine configuration from a .xsa file](https://edf.docs.amd.com/en/latest/shel/using-the-shel-flow-to-create-a-yocto-project-machine-configuration-from-a-xsa-file.html): `sdtgen` and `gen-machine-conf` (step 5)
* [Build EDF Yocto with the xilinx/edf build container](https://edf.docs.amd.com/en/latest/osdev/build-edf-yocto-with-the-edf-build-container.html)
* [Xilinx/yocto-manifests](https://github.com/Xilinx/yocto-manifests): the `repo` manifests used in step 3

The paths below are examples; set them to suit your installation:

```bash
REPO=~<path>/IBM2030                                 # this repository
EDF=<path>/edf                                       # EDF workspace
VITIS=<path-to-xilinx>/2026.2/Vitis                  # Vitis install (contains bin/sdtgen)
XSA=$REPO/zybo2030_wrapper.xsa                       # exported hardware
```

### 0. Main storage initialisation (only if it has changed)

Main storage (`blk_mem_64k_9`) is initialised from `ibm2030.coe`, which is generated from a punched object deck (`pch00d.txt`):

```bash
cd $REPO
gcc -o pch_to_mem utils/pch_to_mem.c
./pch_to_mem < pch00d.txt > ibm2030.coe
```

Each line of the `.coe` file is 9 bits: data bits 0-7 followed by the (odd) parity bit.
Then in Vivado, under Sources > IP Sources, right-click `blk_mem_64k_9` and choose Reset Output Products, then Generate Output Products.

### 1. Vivado: bitstream and hardware export

1. Open `IBM2030.xpr`.
2. Generate Bitstream. Synthesis and implementation are run first if they are out of date.
3. Check Report Timing Summary. A negative WNS means the design may not work reliably.
4. File > Export > Export Hardware, choose Include bitstream, and save as `<REPO>/zybo2030_wrapper.xsa`.
   Do not include the binary (.bin) file unless `-bin_file` is enabled under Settings > Bitstream, otherwise the export fails with "Unable to get BIN file from implementation run".

Or from the Tcl console:

```tcl
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 12
wait_on_run impl_1
write_hw_platform -fixed -include_bit -force -file $REPO/zybo2030_wrapper.xsa
```

### 2. Vitis: bare-metal application (optional)

This step is not needed to boot Linux, because EDF builds its own boot loader (FSBL).

1. Select the `ibm2030` platform component, open Settings, click Switch XSA and select the new `.xsa`.
2. In FLOW, build `ibm2030`, then build `zybo2030`.

### 3. Create the EDF workspace (once)

Allow 100-150GB of disk space and several hours for the first build. If the host is not a supported distribution, install Yocto's buildtools (below) or use AMD's `xilinx/edf` build container ([Build EDF Yocto with the xilinx/edf build container](https://edf.docs.amd.com/en/latest/osdev/build-edf-yocto-with-the-edf-build-container.html)).
AMD's instructions for this step are in [Setting Up the Yocto Environment](https://edf.docs.amd.com/en/latest/yocto/setting-up-the-yocto-environment.html).

Install the Yocto host packages first ([Yocto Project system requirements](https://docs.yoctoproject.org/ref-manual/system-requirements.html)). These are the Ubuntu/Mint names:

```bash
sudo apt install build-essential chrpath cpio debianutils diffstat file gawk gcc git iputils-ping libacl1 \
     locales lz4 python3 python3-git python3-jinja2 python3-pexpect python3-pip python3-subunit socat texinfo \
     unzip wget xz-utils zstd
```

```bash
mkdir -p ~/bin && curl https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo && chmod a+x ~/bin/repo
mkdir -p $EDF && cd $EDF
repo init -u https://github.com/Xilinx/yocto-manifests.git -b refs/tags/amd-edf-rel-v26.11 -m default-edf.xml
repo sync
sources/openembedded-core/scripts/install-buildtools --with-extended-buildtools   # only if host tools are too old
```

### Steps 4-8 with `make`

Once the EDF workspace exists (step 3) and the XSA has been exported (step 1), the `Makefile` in the repository root does steps 4-8. Run it from `$REPO`:

```bash
make                                    # build the SD card image
make sdk                                # also build and install the SDK (step 10)
make sdcard DEV=/dev/sdX CONFIRM=yes    # write the image to an SD card (erases it)
make bootfiles BOOT=/media/$USER/boot   # copy only boot.bin and boot.scr to a mounted card
make check                              # check the tools, the XSA and the utils/ copies
make clean                              # forget what has been done
make help                               # list the targets
```

The settings can be given on the command line or in the environment:

| Setting   | Default                            | Meaning                                   |
|-----------|------------------------------------|-------------------------------------------|
| `EDF`     | `~/Xilinx/edf`                     | EDF workspace                             |
| `VITIS`   | `~/Xilinx/2026.2/Vitis`            | Vitis install (contains `bin/sdtgen`)     |
| `XSA`     | `$REPO/zybo2030_wrapper.xsa`       | exported hardware                         |
| `MACHINE` | `zybo2030`                         | Yocto machine name                        |
| `IMAGE`   | `core-image-minimal`               | image recipe                              |
| `SDK_DIR` | `$EDF/sdk`                         | where `make sdk` installs the SDK         |

For example: `make EDF=/mnt/data/edf VITIS=/mnt/data/2026.2/Vitis`.

`make` builds the image as follows:
* `make check` runs first. It stops if the XSA, the EDF workspace or `sdtgen` is missing, or if a program in `utils` (`ls_dump.c`, `ms_dump.c`, `hdmi_tpg.c`, `chscope.c`, `panelsw.c`) differs from its copy in `edf/meta-user`.
* It copies `edf/meta-user` to `$EDF/sources/meta-user` (step 4). The repository copy is the master; files deleted from it are deleted from the workspace.
* It copies `files`, `jobs` and `utils`, with their subdirectories, into the `s360-jobs` recipe in the workspace (step 4).
* When the XSA changes, it runs `sdtgen` and `gen-machine-conf` (step 5). It uses `gen-machine-conf --force`, because without it a new XSA can leave the old Linux device tree in place. `--force` also appends another `MACHINE` block to `local.conf`, so the `Makefile` restores `local.conf` from a copy it takes first.
* It adds the meta-user layer to the build, if it is not already there, and any missing step 6 lines to `local.conf`.
* It runs `bitbake xilinx-bootbin core-image-minimal` (step 7), and links `zybo2030-sd.wic` in the repository to the `.wic` in the EDF deploy directory.

Each step is redone only when its inputs change: the XSA, any file in `edf/meta-user`, or any file in `files`, `jobs` or `utils`. The record of what has been done is in `.make/`. `make clean` deletes it and the `zybo2030-sd.wic` link, but leaves the EDF build output alone.

`make sdcard` builds the image if needed, writes it to the card with `dd`, and grows the root partition to fill the card (step 8). It needs `sudo`. It refuses if `DEV` is not a whole disk that is removable or on USB. Without `CONFIRM=yes` it only shows the disk's size, model and mount points, so run it once without `CONFIRM` to check that `DEV` is the card.

### 4. Add the project layer (once)

```bash
cp -r $REPO/edf/meta-user $EDF/sources/meta-user
for d in files jobs utils; do
    mkdir -p $EDF/sources/meta-user/recipes-apps/s360-jobs/files/$d
    cp -r $REPO/$d/. $EDF/sources/meta-user/recipes-apps/s360-jobs/files/$d/
done
```

`edf/meta-user` holds:
* the `axibram` driver
* the `s360chan` driver for the channel peripherals (`PCH00D`, `PRT00C`, ...)
* the `channel-scope` driver for the channel scope (`/dev/chscope`)
* the `panel-switches` driver for the front panel switches (`/dev/Sw_Start`, `/dev/SwA`, ...)
* the `ls-dump`, `ms-dump`, `hdmi-tpg`, `s360dev`, `chscope` and `panelsw` recipes
* the `s360-jobs` recipe, which installs the repository's `files`, `jobs` and `utils` directories, with their subdirectories, in `/usr/share/s360/files`, `/usr/share/s360/jobs` and `/usr/share/s360/utils` on the board: card, tape and disk files (`files/rdr`, `files/tape`, `files/dasd`, ...), the sample DOS/360 jobs (source `.jcl`, punched object deck `.pch`, printer listing `.prt`), scripts (`.sh`, installed executable) and the program sources. These files are kept only in the repository, so copy them into the recipe as shown above whenever they change. They are installed read-only: copy a tape or disk file to your home directory before writing to it.
* the U-Boot and kernel configuration fragments
* `system-user.dtsi`

The `.c` sources must be kept the same in `utils` and `edf/meta-user`.

`system-user.dtsi` adds what sdtgen and lopper do not generate for this board:
* the root `compatible` `"xlnx,zynq-7000"`. sdtgen sets only `"xlnx,zybo-z7-20"`, and the kernel oopses in `clk_register_zynq_pll` without it.
* the console `bootargs`
* the two `axi-bram-ctrl` nodes, which lopper removes from the Linux device tree, with the `axi1` and `axi2` aliases used by the `axibram` driver.
* a `phy-handle` for the GEM0 ethernet PHY (RTL8211E at MDIO address 0). Without it the `macb` driver scans every MDIO address, which held up the boot for about 38 seconds after "CAN device driver interface".

If the BRAM controller addresses change in the Vivado address editor, update `reg` in `system-user.dtsi` to match.

### 5. Generate the machine from the XSA (after each hardware export)

```bash
cd $EDF && source edf-init-build-env                 # enters $EDF/build
$VITIS/bin/sdtgen -xsa $XSA -dir $EDF/sdt -force true
gen-machine-conf parse-sdt --hw-description $EDF/sdt -c conf -l conf/local.conf --machine-name zybo2030
bitbake-layers add-layer ../sources/meta-user        # first time only
```

Run `source edf-init-build-env` in every new terminal before using `gen-machine-conf` or `bitbake`. Without it they fail with "No module named 'bb'".
There is no `-board_dts` for the Zybo. `sdtgen` only includes board files for the ZC702, ZC706 and ZedBoard.
AMD describes these tools in [Overview of System Device Tree Generator (SDTGen)](https://edf.docs.amd.com/en/latest/shel/overview-of-system-device-tree-generator-sdtgen.html) and [Running gen-machine-conf](https://edf.docs.amd.com/en/latest/shel/running-gen-machine-conf.html).

### 6. Configure `conf/local.conf` (once)

Edit `$EDF/build/conf/local.conf` and add these lines at the end. If `gen-machine-conf` has already added the `MACHINE` line, do not add it again.

```
MACHINE = "zybo2030"
IMAGE_INSTALL:append = " axibram ls-dump ms-dump hdmi-tpg s360chan s360dev chscope channel-scope s360-jobs"
IMAGE_INSTALL:append = " panel-switches"
IMAGE_INSTALL:append = " panelsw"
IMAGE_INSTALL:append = " picocom"
IMAGE_INSTALL:append = " openssh"
IMAGE_INSTALL:append = " ser2net"
IMAGE_FSTYPES:append = " wic"
ROOT_PARTNUM:pn-u-boot-xlnx-scr = "2"
DEFAULT_UBOOT_XLNX_BOOT_SCR:pn-u-boot-xlnx-scr = "xilinx-default-sd.cmd"
```

The last two lines make `boot.scr` match the `core-image-minimal` `.wic` layout. That card has a FAT boot partition (1) holding `BOOT.bin`, `boot.scr` and `uImage`, and an ext4 root partition (2).
`meta-amd-edf` sets its own boot script and root partition 3, which suit AMD's three-partition disk image and expect the kernel in `/boot` on the root partition.
Without these lines, `boot.scr` does not find the kernel and U-Boot either stops at the `Zynq>` prompt or tries a network boot, failing with "Could not start ethernet@e000b000".

Add any other packages the image needs to `IMAGE_INSTALL`.

### 7. Build

```bash
bitbake xilinx-bootbin                               # BOOT.BIN (FSBL + bitstream + U-Boot)
bitbake core-image-minimal                           # kernel, device tree, rootfs, boot.scr, .wic
bitbake core-image-minimal -c populate_sdk           # cross-compiler and sysroot for utils and Vitis (optional)
```

The output is in `$EDF/build/tmp/deploy/images/zybo2030/`.

### 8. SD card

The `.wic` image is the whole card: a FAT boot partition and an ext4 root filesystem. Writing it erases the card:

```bash
sudo dd if=$EDF/build/tmp/deploy/images/zybo2030/core-image-minimal-zybo2030.rootfs.wic of=/dev/sdX bs=4M conv=fsync
```

Check the device with `lsblk` first. The boot partition contains `BOOT.bin`, `boot.scr` and `uImage`.
After a rebuild that changes only the boot files, you can copy `boot.bin` and `boot.scr` from the deploy directory to the `boot` partition instead of rewriting the whole card.

You can resize the root partition from the host system using:

```
sudo parted /dev/sdX resizepart 2 100%
sudo e2fsck -f /dev/sdX2
sudo resize2fs /dev/sdX2
```

If the card or USB card reader gives I/O or "medium" errors, try a different reader before replacing the card.

### 9. Boot and login

1. Insert the card and set the Zybo boot-mode jumper to SD.
2. Connect to the console at 115200 baud, for example `putty /dev/ttyUSB1 -serial -sercfg 115200,8,n,1,N`. `/dev/ttyUSB0` is the JTAG interface.
3. Power on and log in as `amd-edf` with an empty password. The password has expired, so you must set a new one at the first login. `root` is locked.
4. Check that `/dev/axi1` (main storage) and `/dev/axi2` (local storage) exist and that `dmesg | grep axibram` shows the driver loaded.

`amd-edf` can use `sudo` with its new password.
`/dev/axi1`, `/dev/axi2`, `/dev/chscope` and the channel devices (`/dev/rdr00c`, `/dev/pch00d`, `/dev/prt00e`, ...) are mode 0666, so `ms_dump`, `ls_dump`, `chscope` and `s360dev` run as `amd-edf` without `sudo`. Each driver sets the mode, and installs a udev rule (`/usr/lib/udev/rules.d/60-<driver>.rules`), because udev would otherwise reset the nodes to root-only. `hdmi_tpg` still uses `/dev/mem`, so it needs `sudo`.

#### Ethernet and SSH

The Ethernet port works without any extra setup. `systemd-networkd` gets an address by DHCP, and the MAC address is fixed by the device tree (`local-mac-address` in `system-user.dtsi`). `ip addr show eth0` shows the address.
The image includes the OpenSSH server, so once the `amd-edf` password has been set at the serial console you can log in with `ssh amd-edf@<address>`. `root` cannot log in, because it is locked.

#### HDMI test pattern

The HDMI TX port carries 1920x1080p60 from the Video Test Pattern Generator:
`v_tpg_0` → `axis_subset_converter_0` → `v_axi4s_vid_out_0` → `rgb2dvi_0`. The timing comes from `v_tc_0`, which is fixed at 1080p60 with AXI-Lite turned off.
The whole path runs on the 148.5 MHz pixel clock from `clk_wiz_1`, with its own reset (`proc_sys_reset_0`).

The timing starts at power-on, so the monitor locks to 1080p60 but shows black until the pattern generator is started. Start it with:

```
sudo hdmi_tpg               # colour bars
sudo hdmi_tpg -l            # list the patterns
sudo hdmi_tpg zone_plate -m 4   # a pattern by name, moving
sudo hdmi_tpg -q            # show the registers
sudo hdmi_tpg -s            # stop
```

`hdmi_tpg` writes the generator's registers at `0x43C10000` through `/dev/mem`.

#### Channel devices: card reader, card punch, printer

Each `channel_peripheral` block in the design is an I/O device on the Model 30 multiplexor channel. The `s360chan` driver makes each one a character device named after the block, for example `/dev/pch00d` and `/dev/prt00c`.
`dmesg | grep s360chan` shows the device address, priority, buffer size and interrupt of each.
A new block also needs an alias in `system-user.dtsi` (for example `tap080 = &Channel_Chain_TAP080;`), because the block names do not reach the Linux device tree. A block inside a hierarchy, such as `Channel_Chain`, is labelled with the hierarchy's name in front. Without one, the device is named after its address, for example `/dev/s360-80`.
The driver's interface is described in `edf/meta-user/recipes-modules/s360chan/files/s360chan.h`.

`s360dev` gives a device its behaviour by running the card reader, card punch, printer or tape handler from the Hercules emulator ([spinhawk](https://github.com/rbowler/spinhawk) `cardrdr.c`, `cardpch.c`, `printer.c`, `tapedev.c`).
It takes the device, the device type and the handler's arguments, as in a Hercules device statement:

```
s360dev /dev/pch00d 2540P /home/amd-edf/punch.txt ascii         # card punch to an ASCII file
s360dev /dev/prt00c 1403 /home/amd-edf/print.txt crlf           # printer
s360dev /dev/rdr012 2540R /home/amd-edf/deck.txt ascii eof      # card reader (a block named RDR012)
s360dev /dev/tap080 2401 /home/amd-edf/work.aws                 # tape drive (the TAP080 block)
```

Each device type has a default mode (burst or multiplex) and two speeds: the time between the bytes of one command, and the cycle time, which is the least time from the start of one Read or Write command to the start of the next. They are in the `devtypes` table in `s360dev.c`, and `s360dev -d` (or `s360dev` with no parameters) lists them:

| Type | Device | Byte time | Cycle time | Mode | Speed |
|---|---|---|---|---|---|
| `1442` | reader | 1875 µs | 150 ms | multiplex | 400 cards/min |
| `2501` | reader | 1250 µs | 100 ms | multiplex | 600 cards/min |
| `2540R` | reader | 1 µs | 60 ms | burst | 1000 cards/min |
| `3505` | reader | 1 µs | 75 ms | burst | 800 cards/min |
| `2540P` | punch | 1 µs | 200 ms | burst | 300 cards/min |
| `3525` | punch | 1 µs | 200 ms | burst | 300 cards/min |
| `1403` | printer | 1 µs | 100 ms | burst | 600 lines/min |
| `3211` | printer | 1 µs | 30 ms | burst | 2000 lines/min |
| `2400`, `2400-1`, `2400-2`, `2401` | tape | 33 µs | none | burst | 30 KB/s |
| `2400-3`, `2400-4` | tape | 17 µs | none | burst | 59 KB/s |
| `2415` | tape | 67 µs | none | burst | 15 KB/s |

A byte time of 1 µs is the hardware's minimum, so the channel sets the actual rate. Sense and control commands (including printer Space and Skip) are not delayed.

In burst mode the device stays connected to the channel for the whole transfer. The `1442` and `2501` default to multiplex mode because they are unbuffered, and would hold the channel while the card is read.

Options: `-b` burst mode, `-m` multiplex mode, `-t usec` byte time, `-c usec` cycle time (0 for no limit), `-v` log each command. `kill -HUP` re-opens the files, `kill -USR1` logs the handler settings, counts and device status, and `kill -TERM` stops it.

`s360dev -s` shows the state of one or more devices, even while `s360dev` is running on them:

```
$ s360dev -s /dev/rdr00c
/dev/rdr00c: RDR00C, device 0C, low priority, 80 byte buffer, byte time 1250 us
  status  00000000: last command 00, count 0, idle
  state   00080000: IDLE, in-tags, out-tags OPL, select down, bus out 00
```

The status line shows the last command, the byte count and the device flags (CMD_PENDING, BUSY, DONE, STOPPED, ATTN_PENDING, CONNECTED, RESET, HALTED).
The state line shows the hardware state machine, the in-tags the device is driving, the out-tags from the channel, the select line and Bus Out. If Operational Out is down, the channel is holding the device in reset.

A Write is passed to the handler after its data has been received, when the device has already ended the operation. If the handler then reports an error (for example, the output file cannot be written), the Unit Check is presented on the next command, with the sense bytes kept for a following Sense.
Socket devices (`sockdev`) are not supported.

**Tape.** The tape drives accept all the 2400-series commands (Read, Write, Read Backward, Sense, the spacing, rewind, erase and mode set commands) and use AWSTAPE files. `2400-1` to `2400-4` are the OS/360 unit names: 7-track, 7-track with data conversion, 1600 bpi and 800/1600 bpi.

* Each drive needs its own `channel_peripheral` block and its own `s360dev`. The longest block is the block's `BUFFER_SIZE`, so set that to 8192 (the maximum).
* The file must exist. For a blank tape, create an empty one: `touch work.aws`.
* `ro` after the file name is file protect. `maxsize=<bytes>` sets the length of the tape, with the end-of-tape warning (Unit Exception on Write) `eotmargin=<bytes>` before it.
* Rewind Unload unloads the file and leaves the drive not ready. `kill -HUP` mounts the same file name again; make the name a symbolic link to change tapes. The Model 30 gets no Device End interrupt when the drive becomes ready.
* Mode Set commands are accepted but change nothing: 7-track data is kept as 8-bit bytes, and parity, translation and data conversion are not applied.

#### Front panel switches

The `panel_switch_regs` block holds a register for each of these front panel switches. The `panel-switches` driver makes each one a device:

| Device | Switch | Values |
|---|---|---|
| `/dev/Sw_PowerOff`, `/dev/Sw_Interrupt`, `/dev/Sw_Load`, `/dev/Sw_SystemReset`, `/dev/Sw_RoarReset`, `/dev/Sw_Start`, `/dev/Sw_SetIC`, `/dev/Sw_CheckReset`, `/dev/Sw_Stop`, `/dev/Sw_IntTmr`, `/dev/Sw_Store`, `/dev/Sw_LampTest`, `/dev/Sw_Display` | pushbuttons and toggles | `On`, `Off`, `1`, `0`, or `Press` (on for 100 ms, then off) |
| `/dev/SwA` to `/dev/SwD`, `/dev/SwF` to `/dev/SwJ` | hex rotaries | `0`-`9`, `A`-`F`, or a string of them: the first digit sets this switch and the rest set the following ones, in the order A B C D F G H J (E is skipped). `89AB` written to `/dev/SwA` sets A to D, and `89AB1234` sets A to J. A string longer than the switches left, or not all hex, is refused and changes nothing. |
| `/dev/SwE` | E selector, all three rings | `MS`, `LS` (or `AS`); inner `I` `J` `U` `V` `L` `T` `D` `R` `S` `G` `H` `FI` `FT`; outer `GS` `GT` `GUV` (or `GCD`) `HS` `HT` `HUV` (or `HCD`) `Q` `C` `F` `TT` `TI` `JI`; or the position number `0`-`26` in decimal, in that order |
| `/dev/Sw_Rate` | Rate | `Process`, `InstructionStep`, `SingleCycle`, or `0`-`2` |
| `/dev/Sw_Chk` | Check Control | `Process`, `Diagnostic`, `Disable`, `Stop`, `Restart`, or `0`-`4` |
| `/dev/Sw_AC` | Address Compare | `Process`, `SARDelayedStop`, `SARStop`, `SARRestart`, `ROARResetStoreBypass`, `ROARReset`, `ROARResetWithoutReset`, `EarlyROARStop`, `ROARStop`, `ROARSync`, or `0`-`9` |
| `/dev/Sw_Proc` | ROS Control | `Process`, `InhibitCFStop`, `Scan`, or `0`-`2` |

Values are not case sensitive, and spaces, `_` and `-` in them are ignored. Any start of a name that fits only one position will do: `s` or `sing` for `SingleCycle`, `p` for `Press`, `dia` for `Diagnostic`. A complete name always wins, so `F` on `/dev/SwE` is F, not FI or FT. A start that fits more than one position, such as `di` (Diagnostic or Disable) or `o` (On or Off), is refused. Reading a device gives the setting the CPU is using: the panel switch, the board's pushbuttons and slide switches, and the written value together, after the debounce. So it can differ from what was written; for example `/dev/Sw_Rate` reads `SingleCycle` while the Single Cycle slide switch is on, whatever was written. A pushbutton shows `On` about 2 ms after it is written:

```bash
echo 4 > /dev/SwA
echo 89AB > /dev/SwA   # A=8 B=9 C=A D=B
echo sing > /dev/Sw_Rate
echo p > /dev/Sw_Start
cat /dev/Sw_Rate        # SingleCycle
```

Each value is ORed in the FPGA with the same switch on the MAX7318 panel. So when a device is `Off`, `0` or `Process`, the panel switch is in control; when the panel switch is at Process (or the panel is not fitted), the device is. Set one or the other, not both. A pushbutton must stay on for at least 2 ms to pass the debounce, so use `Press` rather than `On` then `Off`.

`panelsw` does the same by switch name, several switches at a time, 100 ms apart (or `-g` milliseconds, 0-60000):

```bash
panelsw                          # every switch's setting
panelsw E MS A 1000 Display      # E to MS, A-D to 1000, press Display
panelsw rate sing sta            # Rate to Single Cycle, press Start
panelsw -l                       # the switches and their values
panelsw ABCD                     # A-D as one four-digit value (FGHJ for F-J)
panelsw ABCD 1000                # set A-D at once
panelsw -g 500 A 8 B 9          # 500 ms between updates (-g 0 for none)
```

Switch names may be shortened like values: `sta` is Start, but `st` is refused (Start, Stop or Store), and a complete name wins, so `C` is C, not Chk. `Sw_` in front is ignored, and `Check`, `AddressCompare` and `ROSControl` also name Chk, AC and Proc. A pushbutton is pressed for 100 ms and takes no value; every other switch takes the next word as its value, except a switch named last without one, which is shown.

The registers are at `0x40021000` (offsets and codes in `panel_switch_regs.vhd`), and the encoded switches are described in `ibm2030-switches.vhd`. A register reads back the value written to it; the setting in use, which `ibm2030` reports on `PANEL_SWITCH_STATE`, reads at its offset plus `0x80`.

#### 1050 console (device 01F)

The console typewriter, unit 01F, appears in two places at once: on the Pmod RS232 adapter on JA, and on Linux as `/dev/ttyUL0` (an AXI UART Lite, block `CONSOLE`). Everything the CPU prints goes to both. Characters typed on either are passed to the CPU one at a time, so both can be used together.

```
picocom -b 9600 -p o /dev/ttyUL0
```

Use 9600 baud, 8 data bits and odd parity on both. picocom exits with Ctrl+A Ctrl+X.

The console is also on the network: `telnet <address>` (port 23) connects to `/dev/ttyUL0` through `ser2net`, configured in `/etc/ser2net/ser2net.yaml` (from `edf/meta-user/recipes-connectivity/ser2net`). There is no login, so anyone who can reach the Zybo can use the console. One telnet client is connected at a time, and a new one takes over from the old. Do not run picocom on `/dev/ttyUL0` while a telnet client is connected, because the two would share the input. Leave telnet with Ctrl+] and then `quit`.

The attachment converts between EBCDIC and ASCII, so this is a plain ASCII terminal. The CPU accepts input only while it is running a Read CCW: characters typed at any other time are discarded, and there is no Request key. A Read ends with Ctrl+D (end of block) or when the CCW count runs out; Enter does not end it. Ctrl+U cancels the Read.

#### Channel scope

`channel_scope` is a logic analyser for the multiplexor channel. It sits in the channel chain between `ibm2030_0` and the first device, passes every signal straight through, and records Bus Out, Bus In and all the tags in block RAM each time any of them changes, with the time since the previous change.
Its register map and sample format are described at the top of `IBM2030.srcs/sources_1/new/channel_scope.vhd`.

`chscope` sets the trigger, arms the scope and writes the capture as a VCD file for GTKWave, or as a listing with `-l`:

```
chscope -T CMD_OUT,BUSO=02 -e -p 90% -o read.vcd capture        # a Read command (02) and what follows
chscope -T ADR_OUT,BUSO=0C -l capture                           # selection of device 00C, as a listing
chscope -l -t 5 capture             # whatever happens in the next 5 seconds (Ctrl-C to stop early)
chscope status                      # registers and the live channel signals
chscope live                        # the channel signals as they change (polled)
```

`-T` takes terms separated by commas: a tag name (`CMD_OUT` for 1, `!CMD_OUT` for 0, or `CMD_OUT=1`), `BUSO=<hex>` and `BUSI=<hex>` for the bus bytes, and `BUSO.P`/`BUSI.P` for the parity lines. With no `-T` the scope triggers at once. `-e` triggers on a change to a match instead of any match, and `-p` sets how many entries to keep from the trigger on (the rest of the buffer holds what came before it).
The buffer holds 4096 changes by default (the `DEPTH` parameter). Bus bytes are shown with IBM bit 0 as the most significant bit, and `!` in a listing marks bad parity.
`chscope` maps the scope through `/dev/chscope`, from the `channel-scope` driver. Without the driver, or with `-a <address>`, it uses `/dev/mem` instead, which needs `sudo`; the address then comes from the device tree, or from `-a`.

For passwordless root login on the console, add the following to `local.conf` and rebuild. Only do this on a trusted network:

```
EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login"
```

### 10. Vitis Linux applications

Build the SDK with `bitbake core-image-minimal -c populate_sdk` (step 7), then install it:

```bash
$EDF/build/tmp/deploy/sdk/amd-edf-glibc-x86_64-core-image-minimal-cortexa9t2hf-neon-zybo2030-toolchain-*.sh -y -d $EDF/sdk
```

The `zybo2030` Vitis component (`zybo2030/vitis-comp.json`) uses this SDK:
* Sysroot: `$EDF/sdk/sysroots/cortexa9t2hf-neon-amd-linux-gnueabi`
* Use Sysroot Toolchain: enabled
* Sysroot Toolchain: `$EDF/sdk/sysroots/x86_64-amdedfsdk-linux/usr/bin/arm-amd-linux-gnueabi`. This is the directory that contains `arm-amd-linux-gnueabi-gcc`.

When Vitis runs the compiler directly, it does not use the SDK's `environment-setup` script, so the compiler defaults to soft-float.
`zybo2030/UserConfig.cmake` therefore adds `-mthumb -mfpu=neon -mfloat-abi=hard -mcpu=cortex-a9` to the compiler and linker flags. Without them the build fails with `gnu/stubs-soft.h: No such file or directory`.
After changing the SDK, delete `zybo2030/build` so that CMake picks up the new compiler.

The same SDK can build `utils` by hand: `. $EDF/sdk/environment-setup-cortexa9t2hf-neon-amd-linux-gnueabi; $CC -o ls_dump utils/ls_dump.c`.

### 11. From the Zybo command line
 1. The device /dev/axi1 is mapped to the 64k of Main Storage for reading and writing
 2. The device /dev/axi2 is mapped to the 2k of Local Storage for reading and writing
 3. The utility ms\_dump will print, modify, save and load the contents of the 64k Main Storage, ms\_dump -h for help
 4. The utility ls\_dump will print and modify the contents of the 2k Local Storage area in a readable format, ls\_dump -h for help

Apologies for the varied quality of the VHDL.  This project has taken over 10 years and I have not necessarily re-visited code that was written early on.  So there is a variety of styles and conventions.  In my defence, it works (or seems to).

Lawrence Wilkinson
lawrence@ljw.me.uk
2026/11/10

