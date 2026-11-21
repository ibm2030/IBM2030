SUMMARY = "Run Hercules card reader, card punch and printer handlers on the IBM 2030 channel"
DESCRIPTION = "s360dev connects a Hercules unit record device handler (cardrdr.c, \
cardpch.c or printer.c from spinhawk) to a channel_peripheral through the \
s360chan driver, so the Model 30 sees a real reader, punch or printer. \
Example: s360dev /dev/pch00d 2540P /home/root/punch.txt ascii"
SECTION = "apps"
LICENSE = "MIT & QPL-1.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302 \
                    file://spinhawk/COPYRIGHT;md5=e07775a549943570c0df00d9e8cef60d"

# The Hercules device handlers, unchanged, at a fixed commit
SRC_URI = "git://github.com/rbowler/spinhawk.git;protocol=https;branch=master;destsuffix=spinhawk \
           file://s360dev.c \
           file://hercompat.c \
           file://compat/hercules.h \
           file://compat/hstdinc.h \
           file://compat/devtype.h \
           file://compat/opcode.h \
           file://compat/sockdev.h \
          "
SRCREV = "a3f61380c9702478afdb8bf34efb6a97a406b016"

S = "${UNPACKDIR}"

# s360chan.h
DEPENDS = "s360chan"
RRECOMMENDS:${PN} = "kernel-module-s360chan"

HERCULES_HANDLERS = "cardrdr.c cardpch.c printer.c"

do_compile() {
	# Compile the handlers from a directory of their own, so that their
	# #include "hercules.h" finds compat/ rather than Hercules' own headers
	rm -rf ${B}/hercules
	mkdir -p ${B}/hercules
	for f in ${HERCULES_HANDLERS}; do
		cp ${S}/spinhawk/$f ${B}/hercules/
		${CC} ${CFLAGS} -w -I${S}/compat -c ${B}/hercules/$f -o ${B}/hercules/${f%.c}.o
	done
	${CC} ${CFLAGS} -Wall -I${S}/compat -c ${S}/hercompat.c -o ${B}/hercompat.o
	${CC} ${CFLAGS} -Wall -I${S}/compat -c ${S}/s360dev.c -o ${B}/s360dev.o
	${CC} ${LDFLAGS} -o ${B}/s360dev ${B}/s360dev.o ${B}/hercompat.o ${B}/hercules/*.o -lpthread
}

do_install() {
	install -d ${D}${bindir}
	install -m 0755 ${B}/s360dev ${D}${bindir}/s360dev
}
