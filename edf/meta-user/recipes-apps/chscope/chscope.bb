SUMMARY = "Capture the S/360 multiplexor channel with channel_scope"
DESCRIPTION = "chscope sets the trigger of the channel_scope block (between \
ibm2030_0 and the first channel device), arms it and writes the captured \
bus and tags as a VCD file for GTKWave or as a listing, through /dev/mem. \
Source: utils/chscope.c in the IBM2030 repository (keep files/chscope.c in \
step with it)."
SECTION = "apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://chscope.c"

S = "${UNPACKDIR}"

do_compile() {
	${CC} ${CFLAGS} ${LDFLAGS} -Wall -o chscope chscope.c
}

do_install() {
	install -d ${D}${bindir}
	install -m 0755 chscope ${D}${bindir}/chscope
}

# /dev/chscope, so that chscope runs without root
RRECOMMENDS:${PN} = "kernel-module-channel-scope"
