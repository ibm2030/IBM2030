SUMMARY = "Set and show the IBM 2030 front panel switches"
DESCRIPTION = "panelsw sets front panel switches by name, through the \
/dev/Sw_* devices of the panel-switches driver: it presses pushbuttons for \
100 ms and sets rotary and selector switches to a value, several in turn \
100 ms apart, and shows their settings. Names and values may be shortened. \
Source: utils/panelsw.c in the IBM2030 repository (keep files/panelsw.c in \
step with it)."
SECTION = "apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://panelsw.c"

S = "${UNPACKDIR}"

do_compile() {
	${CC} ${CFLAGS} ${LDFLAGS} -Wall -o panelsw panelsw.c
}

do_install() {
	install -d ${D}${bindir}
	install -m 0755 panelsw ${D}${bindir}/panelsw
}

# The /dev/Sw_* devices
RRECOMMENDS:${PN} = "kernel-module-panel-switches"
