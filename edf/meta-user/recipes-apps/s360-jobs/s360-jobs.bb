SUMMARY = "Sample DOS/360 jobs and tools for the IBM 2030, from utils/"
DESCRIPTION = "Installs every file in utils/ of the IBM2030 repository in \
/usr/share/s360/jobs: the sample jobs (*.jcl job source, *.pch punched object \
deck, *.prt printer listing), card reader input (*.in), scripts (*.sh, \
installed executable) and the program sources. The files are not kept in this \
layer: make copies utils/ into files/jobs/ in the EDF workspace (README step 4)."
SECTION = "apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://jobs"

S = "${UNPACKDIR}"

inherit allarch

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
	install -d ${D}${datadir}/s360/jobs
	n=0
	for f in ${S}/jobs/*; do
		test -f "$f" || continue
		case "$f" in
		*.sh) mode=0755 ;;
		*)    mode=0644 ;;
		esac
		install -m $mode "$f" ${D}${datadir}/s360/jobs/
		n=$(expr $n + 1)
	done
	test $n -gt 0 || bbfatal "files/jobs is empty: copy utils/* there (README step 4)"
}

FILES:${PN} = "${datadir}/s360/jobs"

# Scripts may name any interpreter on their #! line; do not make the package
# depend on it
INSANE_SKIP:${PN} += "file-rdeps"
