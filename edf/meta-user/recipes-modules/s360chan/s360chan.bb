SUMMARY = "IBM 2030 channel peripheral (S/360 I/O device) driver"
DESCRIPTION = "Kernel module for the channel_peripheral FPGA block: each \
xlnx,channel-peripheral-1.0 device tree node becomes /dev/<name> (e.g. \
/dev/pch00d), through which a user program supplies the device behaviour. \
Also installs the user interface header s360chan.h."
SECTION = "kernel/modules"
LICENSE = "GPL-2.0-only"
LIC_FILES_CHKSUM = "file://COPYING;md5=12f884d2ae1ff87c09e5b7ccc2c4ca7e"

inherit module

SRC_URI = "file://Makefile \
           file://s360chan.c \
           file://s360chan.h \
           file://COPYING \
          "

S = "${UNPACKDIR}"

# Load at boot (in addition to modalias autoloading from the DT match)
KERNEL_MODULE_AUTOLOAD += "s360chan"

# User interface header, for programs such as s360dev
do_install:append() {
	install -d ${D}${includedir}
	install -m 0644 ${S}/s360chan.h ${D}${includedir}/s360chan.h
}
FILES:${PN}-dev += "${includedir}/s360chan.h"

# Mode 0666 for the device nodes (udev would otherwise make them root-only)
SRC_URI += "file://60-s360chan.rules"
do_install:append() {
	install -d ${D}${nonarch_base_libdir}/udev/rules.d
	install -m 0644 ${S}/60-s360chan.rules ${D}${nonarch_base_libdir}/udev/rules.d/
}
FILES:${PN} += "${nonarch_base_libdir}/udev/rules.d/60-s360chan.rules"
