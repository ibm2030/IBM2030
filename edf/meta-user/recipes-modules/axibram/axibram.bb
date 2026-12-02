SUMMARY = "Recipe for  build an external axibram Linux kernel module"
SECTION = "PETALINUX/modules"
LICENSE = "GPL-2.0-only"
LIC_FILES_CHKSUM = "file://COPYING;md5=12f884d2ae1ff87c09e5b7ccc2c4ca7e"

inherit module

INHIBIT_PACKAGE_STRIP = "1"

SRC_URI = "file://Makefile \
           file://axibram.c \
	   file://COPYING \
          "

S = "${UNPACKDIR}"

# Load at boot (in addition to modalias autoloading from the DT match)
KERNEL_MODULE_AUTOLOAD += "axibram"

# The inherit of module.bbclass will automatically name module packages with
# "kernel-module-" prefix as required by the oe-core build environment.

# Mode 0666 for the device nodes (udev would otherwise make them root-only)
SRC_URI += "file://60-axibram.rules"
do_install:append() {
	install -d ${D}${nonarch_base_libdir}/udev/rules.d
	install -m 0644 ${S}/60-axibram.rules ${D}${nonarch_base_libdir}/udev/rules.d/
}
FILES:${PN} += "${nonarch_base_libdir}/udev/rules.d/60-axibram.rules"
