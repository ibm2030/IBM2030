SUMMARY = "Files, sample DOS/360 jobs and tools for the IBM 2030"
DESCRIPTION = "Installs files/, jobs/ and utils/ of the IBM2030 repository, \
with their subdirectories, in /usr/share/s360/files, /usr/share/s360/jobs and \
/usr/share/s360/utils: card, tape and disk files, the sample jobs (*.jcl job \
source, *.pch punched object deck, *.prt printer listing), scripts (*.sh, \
installed executable) and the program sources. The files are not kept in this \
layer: make copies the three directories into files/ in the EDF workspace \
(README step 4)."
SECTION = "apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SHARE_DIRS = "files jobs utils"
SRC_URI = "file://files file://jobs file://utils"

S = "${UNPACKDIR}"

inherit allarch

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
	n=0
	for d in ${SHARE_DIRS}; do
		install -d ${D}${datadir}/s360/$d
		test -d ${S}/$d || continue
		cp -R --no-dereference --preserve=mode,links,timestamps ${S}/$d/. ${D}${datadir}/s360/$d/
		n=$(expr $n + $(find ${S}/$d -type f | wc -l))
	done
	test $n -gt 0 || bbfatal "files/ is empty: copy files/, jobs/ and utils/ there (README step 4)"
	# Readable by all; scripts executable
	find ${D}${datadir}/s360 -type d -exec chmod 0755 {} +
	find ${D}${datadir}/s360 -type f -exec chmod 0644 {} +
	find ${D}${datadir}/s360 -type f -name '*.sh' -exec chmod 0755 {} +
}

FILES:${PN} = "${datadir}/s360"

# Scripts may name any interpreter on their #! line; do not make the package
# depend on it
INSANE_SKIP:${PN} += "file-rdeps"
