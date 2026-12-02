SUMMARY = "IBM 2030 channel_scope driver: /dev/chscope"
DESCRIPTION = "Kernel module for the channel_scope FPGA block: the \
xlnx,channel-scope-1.0 device tree node becomes /dev/chscope (mode 0666), \
which chscope maps to read the scope without root or /dev/mem."
SECTION = "kernel/modules"
LICENSE = "GPL-2.0-only"
LIC_FILES_CHKSUM = "file://COPYING;md5=12f884d2ae1ff87c09e5b7ccc2c4ca7e"

inherit module

SRC_URI = "file://Makefile \
           file://channel_scope.c \
           file://COPYING \
          "

S = "${UNPACKDIR}"

# Load at boot (in addition to modalias autoloading from the DT match)
KERNEL_MODULE_AUTOLOAD += "channel_scope"

# Mode 0666 for the device nodes (udev would otherwise make them root-only)
SRC_URI += "file://60-channel_scope.rules"
do_install:append() {
	install -d ${D}${nonarch_base_libdir}/udev/rules.d
	install -m 0644 ${S}/60-channel_scope.rules ${D}${nonarch_base_libdir}/udev/rules.d/
}
FILES:${PN} += "${nonarch_base_libdir}/udev/rules.d/60-channel_scope.rules"
