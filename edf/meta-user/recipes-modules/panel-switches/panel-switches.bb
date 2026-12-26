SUMMARY = "IBM 2030 front panel switches driver"
DESCRIPTION = "Kernel module for the panel_switch_regs FPGA block: each front \
panel switch becomes a device such as /dev/Sw_Start, /dev/SwA or /dev/Sw_Rate, \
which sets the switch from a written value (On, Off, Press, a hex digit or a \
position name) and reads back its setting."
SECTION = "kernel/modules"
LICENSE = "GPL-2.0-only"
LIC_FILES_CHKSUM = "file://COPYING;md5=12f884d2ae1ff87c09e5b7ccc2c4ca7e"

inherit module

SRC_URI = "file://Makefile \
           file://panel_switches.c \
           file://COPYING \
           file://60-panel_switches.rules \
          "

S = "${UNPACKDIR}"

# Load at boot (in addition to modalias autoloading from the DT match)
KERNEL_MODULE_AUTOLOAD += "panel_switches"

# Mode 0666 for the device nodes (udev would otherwise make them root-only)
do_install:append() {
	install -d ${D}${nonarch_base_libdir}/udev/rules.d
	install -m 0644 ${S}/60-panel_switches.rules ${D}${nonarch_base_libdir}/udev/rules.d/
}
FILES:${PN} += "${nonarch_base_libdir}/udev/rules.d/60-panel_switches.rules"
