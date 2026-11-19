SUMMARY = "Start the Video Test Pattern Generator on the Zybo HDMI output"
DESCRIPTION = "hdmi_tpg sets the size, colour format and pattern of v_tpg_0 \
(0x43C10000) through /dev/mem and starts it with auto-restart, giving a \
1920x1080 test pattern on HDMI TX. Source: utils/hdmi_tpg.c in the IBM2030 \
repository (keep files/hdmi_tpg.c in step with it)."
SECTION = "apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://hdmi_tpg.c"

S = "${UNPACKDIR}"

do_compile() {
	${CC} ${CFLAGS} ${LDFLAGS} -Wall -o hdmi_tpg hdmi_tpg.c
}

do_install() {
	install -d ${D}${bindir}
	install -m 0755 hdmi_tpg ${D}${bindir}/hdmi_tpg
}
