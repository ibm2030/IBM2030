# An IBM System/360 Model 30 in VHDL, modified for the Zynq SoC.

Lawrence Wilkinson lawrence@ljw.me.uk http://www.ljw.me.uk/ibm360

THIS IS A WORK IN PROGRESS

There are four main components to this release:
* VHDL for the CPU (with 64k storage) and Multiplexer channel
* The microcode image (4k x 55)
* The I/O support devices (Block Diagram)
* The processor configuration

I am not claiming copyright to the microcode image - this is based on IBM manuals from 1964-1965 which may or may not be copyrighted themselves.

The VHDL is based on the IBM Maintenance Diagram Manual (MDM), which can be found on Bitsavers.

As supplied, the compiled system is suitable for a Digilent Zybo Z7-20 board, see https://store.digilentinc.com/zybo-z7-zynq-7000-arm-fpga-soc-development-board/
It uses the following I/O:
* VGA output via Digilent VGA adapter on JC/JD
* Serial console output via Digilent RS232 adapter on JA
** TX (K16)
** RX (K14)
* HDMI output
* SPI output for Front Panel LEDs
** CLK (V8)
** LOAD (W8)
** DIN (U7)
* SPI input for Front Panel Switches
** SCL (V12)
** SDA (W16)
* Parallel I/O for a subset of the switches and LEDs
** BTN0 (K18) Reset
** BTN1 (P16) Start
** BTN2 (K19) Load
** BTN3 (Y16) Stop
** SW0 (G15) Lamp Test
** SW1 (P15) Single Cycle
** SW2 (W13) Single Instruction
** SW3 (T16)
** LD0 (M14) MAN
** LD1 (M15) WAIT
** LD2 (G14) TEST
** LD3 (D18) LOAD

If using an alternative board, it may be sufficient to modify the UCF file to reallocate inputs and outputs

These files can be compiled using Xilinx Vivado v2026.1 (and presumably later versions.)

Building the SD card (Zybo Z7-20, Linux boot)
---------------------------------------------

These steps take a modified VHDL design through to a bootable SD card. They were last used with Vivado/Vitis 2026.1 and PetaLinux 2025.2.
The paths below are examples; set them to suit your installation:

```bash
REPO=~<path>/IBM2030                               # this repository
PLNX=<path-to-petalinux>                           # PetaLinux install (contains settings.sh)
PROJ=$PLNX/zynq_petalinux                          # PetaLinux project
XSA=$REPO/zybo2030_wrapper.xsa                     # exported hardware
```

The PetaLinux project configuration is kept in `petalinux/zynq_petalinux/project-spec`. This is a copy of `$PROJ/project-spec`, so keep the two in step.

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

This step is not needed to boot Linux, because PetaLinux builds its own boot loader (FSBL).

1. Select the `ibm2030` platform component, open Settings, click Switch XSA and select the new `.xsa`.
2. In FLOW, build `ibm2030`, then build `zybo2030`.
3. Vitis 2026.1 only: if the BSP is regenerated, change `cmake_minimum_required(VERSION 3.3)` to `3.5` in the `xiltimer` and `xilffs` `.cmake` files under `<REPO>/ibm2030/zynq_fsbl/zynq_fsbl_bsp/libsrc/`, or set `CMAKE_POLICY_VERSION_MINIMUM=3.5`.

### 3. PetaLinux: boot files

```bash
cd $PROJ
source $PLNX/settings.sh

petalinux-config --get-hw-description=$XSA --silentconfig
grep -E 'SERIAL_PS7_UART_1|PRIMARY_SD_PS7_SD_0' project-spec/configs/config   # both should be =y

petalinux-build
petalinux-package --boot --fsbl images/linux/zynq_fsbl.elf --fpga images/linux/system.bit --u-boot --force
```

If the `grep` shows nothing, run `petalinux-config` without `--silentconfig` and, under Subsystem Hardware Settings, set Serial to `ps7_uart_1`, Primary SD to `ps7_sd_0` and Ethernet to `ps7_ethernet_0`.
If AXI peripherals were added or renamed in the block design, check that the `axi1` and `axi2` aliases in `project-spec/meta-user/recipes-bsp/device-tree/files/system-user.dtsi` still point to the BRAM controllers.

The output is in `$PROJ/images/linux`: `BOOT.BIN`, `boot.scr` and `image.ub`.

### 4. SD card

The SD card has a 32MB+ FAT partition labelled `PLBOOT`. Check with `lsblk` which device it is (here `/dev/sdb1`).

```bash
I=$PROJ/images/linux
udisksctl mount -b /dev/sdb1
cp $I/BOOT.BIN $I/boot.scr $I/image.ub /media/$USER/PLBOOT/ && sync

# OPTIONAL Remount so the check reads the card rather than the page cache
udisksctl unmount -b /dev/sdb1 && udisksctl mount -b /dev/sdb1
for f in BOOT.BIN boot.scr image.ub; do cmp $I/$f /media/$USER/PLBOOT/$f && echo "$f OK"; done
# End OPTIONAL

udisksctl unmount -b /dev/sdb1
```

If U-Boot reports that the ramdisk image is corrupted, the copy on the card is bad. Re-run the check above, and replace the card if it fails.

### 5. Boot

1. Insert the card and set the Zybo boot-mode jumper to SD.
2. Connect to the console at 115200 baud: `picocom -b 115200 /dev/ttyUSB1` (`/dev/ttyUSB0` is the JTAG port).
3. Power on and log in.
4. Check that `/dev/axi1` (main storage) and `/dev/axi2` (local storage) exist and that `dmesg | grep axibram` shows the driver loaded.

### 6. From the Zybo command line
 1. The device /dev/axi1 is mapped to the 64k of Main Storage for reading and writing
 2. The device /dev/axi2 is mapped to the 2k of Local Storage for reading and writing
 3. The utility ms\_dump will print, modify, save and load the contents of the 64k Main Storage, ms\_dump -h for help
 4. The utility ls\_dump will print and modify the contents of the 2k Local Storage area in a readable format, ls\_dump -h for help

Building with AMD EDF instead of PetaLinux (untested)
-----------------------------------------------------

PetaLinux ended with release 2025.2. Its replacement is the AMD Embedded Development Framework (EDF), which is AMD's Yocto Project layers without the `petalinux-*` commands.
These steps replace step 3 above. They are based on EDF release `amd-edf-rel-v26.11` (Yocto Wrynose) and Vitis 2026.2, but have not yet been run for this project.
EDF has no board support for the Zybo, so the machine is generated from the exported `.xsa`, as the PetaLinux project does.
See the [PetaLinux to EDF Migration Guide](https://edf.docs.amd.com/en/latest/petalinux-to-edf-migration-guide.html) and [Setting Up the Yocto Environment](https://edf.docs.amd.com/en/latest/yocto/setting-up-the-yocto-environment.html).

Allow 100-150GB of disk space and several hours for the first build. If the host is not a supported distribution, install Yocto's buildtools (below) or use AMD's `xilinx/edf` build container.

### E1. Create the EDF workspace (once)

Install the Yocto host packages first. These are the Ubuntu/Mint names:

```bash
sudo apt install build-essential chrpath cpio debianutils diffstat file gawk gcc git iputils-ping libacl1 \
     locales lz4 python3 python3-git python3-jinja2 python3-pexpect python3-pip python3-subunit socat texinfo \
     unzip wget xz-utils zstd
```

```bash
EDF=<path>/edf                                       # EDF workspace
VITIS=<path-to-xilinx>/2026.2/Vitis                  # Vitis install (contains bin/sdtgen)

mkdir -p ~/bin && curl https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo && chmod a+x ~/bin/repo
mkdir -p $EDF && cd $EDF
repo init -u https://github.com/Xilinx/yocto-manifests.git -b refs/tags/amd-edf-rel-v26.11 -m default-edf.xml
repo sync
sources/openembedded-core/scripts/install-buildtools --with-extended-buildtools   # only if host tools are too old
```

### E2. Add the project layer (once)

```bash
cp -r $REPO/petalinux/zynq_petalinux/project-spec/meta-user $EDF/sources/meta-user
cd $EDF/sources/meta-user
rm -rf meta-xilinx-tools conf/petalinuxbsp.conf      # PetaLinux XSCT flow only
sed -i 's/LAYERSERIES_COMPAT_meta-user = "scarthgap"/LAYERSERIES_COMPAT_meta-user = "wrynose"/' conf/layer.conf
sed -i 's/^S = "${WORKDIR}"/S = "${UNPACKDIR}"/' recipes-apps/*/*.bb recipes-modules/axibram/axibram.bb   # Wrynose rejects S = ${WORKDIR}
sed -i '/CONFIG_SYS_CONFIG_NAME="platform-top"/d' recipes-bsp/u-boot/files/bsp.cfg   # zynq-common.h is the default
rm recipes-bsp/device-tree/device-tree-sdt.inc       # refers to system-conf.dtsi, which only PetaLinux generates
cat > recipes-bsp/device-tree/files/system-user.dtsi <<'EOF'
/*
 * EDF/lopper removes axi-bram-ctrl nodes from the Linux device tree (it treats
 * them as memory), so add them back here for the axibram driver.
 * Addresses and sizes must match the Vivado address editor.
 */
/ {
	/*
	 * sdtgen sets only "xlnx,zybo-z7-20" (from the XSA board part). Linux's
	 * Zynq machine code (SLCR mapping, clocks) only runs for "xlnx,zynq-7000",
	 * and without it the kernel oopses in clk_register_zynq_pll.
	 */
	compatible = "digilent,zynq-zybo-z7", "xlnx,zynq-7000";

	chosen {
		/* boot.scr appends root=PARTUUID=... ro rootwait */
		bootargs = "console=ttyPS0,115200 earlycon";
		stdout-path = "serial0:115200n8";
	};
};

&amba_pl {
	axi_bram_ctrl_0: axi-bram-ctrl-0@40000000 {
		compatible = "xlnx,axi-bram-ctrl-4.1", "xlnx,axi-bram-ctrl";
		reg = <0x40000000 0x10000>;	/* main storage, 64K */
		clocks = <&clkc 15>;
	};
	axi_bram_ctrl_1: axi-bram-ctrl-1@40020000 {
		compatible = "xlnx,axi-bram-ctrl-4.1", "xlnx,axi-bram-ctrl";
		reg = <0x40020000 0x800>;	/* local storage, 2K */
		clocks = <&clkc 15>;
	};
};

/ {
	aliases {
		/* /dev/axi1 and /dev/axi2 via the axibram kernel module */
		axi1 = &axi_bram_ctrl_0;
		axi2 = &axi_bram_ctrl_1;
	};
};
EOF
cat > recipes-bsp/device-tree/device-tree.bbappend <<'EOF'
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Include system-user.dtsi (axi1/axi2 aliases) in the generated device tree.
# EXTRA_DT_INCLUDE_FILES also adds the file to SRC_URI.
EXTRA_DT_INCLUDE_FILES:append = " system-user.dtsi"
EOF
```

Then make these edits by hand:
* In `conf/layer.conf`, remove the `BBFILES_DYNAMIC` lines that refer to `meta-xilinx-tools`.
* In `recipes-bsp/u-boot/u-boot-xlnx_%.bbappend`, drop `platform-top.h`, leaving `SRC_URI:append = " file://bsp.cfg"`. AMD's guide says the build fails otherwise.

The layer holds the `axibram` driver, the `ls-dump` and `ms-dump` recipes, and `system-user.dtsi` with the `axi1` and `axi2` aliases.

### E3. Generate the machine from the XSA (after each hardware export)

```bash
cd $EDF && source edf-init-build-env                 # enters $EDF/build
$VITIS/bin/sdtgen -xsa $XSA -dir $EDF/sdt -force true
gen-machine-conf parse-sdt --hw-description $EDF/sdt -c conf -l conf/local.conf --machine-name zybo2030
bitbake-layers add-layer ../sources/meta-user        # first time only
```

Run `source edf-init-build-env` in every new terminal before using `gen-machine-conf` or `bitbake`. Without it they fail with "No module named 'bb'".
There is no `-board_dts` for the Zybo. `sdtgen` only includes board files for the ZC702, ZC706 and ZedBoard.

### E4. Configure `conf/local.conf` (once)

Edit `$EDF/build/conf/local.conf` and add these lines at the end. If `gen-machine-conf` has already added the `MACHINE` line, do not add it again.

```
MACHINE = "zybo2030"
IMAGE_INSTALL:append = " axibram ls-dump ms-dump"
IMAGE_FSTYPES:append = " wic"
ROOT_PARTNUM:pn-u-boot-xlnx-scr = "2"
DEFAULT_UBOOT_XLNX_BOOT_SCR:pn-u-boot-xlnx-scr = "xilinx-default-sd.cmd"
```

The last two lines make `boot.scr` match the `core-image-minimal` `.wic` layout. That card has a FAT boot partition (1) holding `BOOT.bin`, `boot.scr` and `uImage`, and an ext4 root partition (2).
`meta-amd-edf` sets its own boot script and root partition 3, which suit AMD's three-partition disk image and expect the kernel in `/boot` on the root partition.
Without these lines, `boot.scr` does not find the kernel and U-Boot either stops at the `Zynq>` prompt or tries a network boot, failing with "Could not start ethernet@e000b000".

The console should be `ttyPS0` at 115200, from UART1 in the hardware. Check `SERIAL_CONSOLES` in the generated machine `.conf`.
Other packages that were enabled with `petalinux-config -c rootfs` must also be added to `IMAGE_INSTALL`.

### E5. Build

```bash
bitbake xilinx-bootbin                               # BOOT.BIN (FSBL + bitstream + U-Boot)
bitbake core-image-minimal                           # kernel, device tree, rootfs, boot.scr, .wic
bitbake core-image-minimal -c populate_sdk           # cross-compiler and sysroot for utils and Vitis (optional)
```

The output is in `$EDF/build/tmp/deploy/images/zybo2030/`.

### E6. SD card

EDF's `.wic` image has a FAT boot partition and an ext4 root filesystem. This differs from the PetaLinux layout, where the root filesystem is a ramdisk inside `image.ub`. The whole card is written at once, which erases it:

```bash
sudo dd if=$EDF/build/tmp/deploy/images/zybo2030/core-image-minimal-zybo2030.rootfs.wic of=/dev/sdX bs=4M conv=fsync
```

Check the device with `lsblk` first. The boot partition contains `BOOT.bin`, `boot.scr` and `uImage`.
After a rebuild that changes only the boot files, you can copy `boot.bin` and `boot.scr` from the deploy directory to the `boot` partition instead of rewriting the whole card.
To keep a ramdisk instead, use `IMAGE_FSTYPES:append = " cpio.gz.u-boot"` and copy the boot files to `PLBOOT` as in step 4. Check that `boot.scr` loads the file names that EDF produces.

You can resize the root partition from the host system using:

```
sudo parted /dev/sdX resizepart 2 100%
sudo e2fsck -f /dev/sdX2
sudo resize2fs /dev/sdX2
```

#### E7. Login

The Linux console is accessible through the the USB port using a command like:

```
putty /dev/ttyUSB1 -serial -sercfg 115200,8,n,1,N
```

Note that /dev/ttyUSB0 is the JTAG interface.

The EDF image has no PetaLinux `petalinux` user. Log in on the console as `amd-edf` with an empty password.
The password has expired, so you must set a new one at the first login. `root` is locked.
`amd-edf` can use `sudo` with its new password. `/dev/axi1` and `/dev/axi2` are normally root-only, so run the tools as `sudo ms_dump ...` and `sudo ls_dump ...`.

For passwordless root login on the console, as with PetaLinux debug builds, add the following to `local.conf` and rebuild. Only do this on a trusted network:

```
EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login"
```

### E8 Linux applications

Point the Vitis component's Sysroot at the new SDK's target sysroot.
Point its Sysroot Toolchain at the directory that contains `arm-*-gcc`, for example `<sdk>/sysroots/x86_64-*-linux/usr/bin/arm-*-linux-gnueabi`.
If the compiler defaults to soft-float, add `-mthumb -mfpu=neon -mfloat-abi=hard -mcpu=cortex-a9` to the compiler and linker flags, as in `zybo2030/UserConfig.cmake`. Without them the build fails with `gnu/stubs-soft.h: No such file or directory`.

Apologies for the varied quality of the VHDL.  This project has taken over 10 years and I have not necessarily re-visited code that was written early on.  So there is a variety of styles and conventions.  In my defence, it works (or seems to).

Lawrence Wilkinson
lawrence@ljw.me.uk
2026/11/10

