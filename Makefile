# Build the Zybo Z7-20 SD card image with AMD EDF (Yocto) from the exported
# hardware (zybo2030_wrapper.xsa) and the drivers and programs in edf/meta-user.
# This automates README "Building the SD card" steps 4-8. The EDF workspace
# (step 3) must already exist.
#
#   make                 build the SD card image (zybo2030-sd.wic -> EDF deploy dir)
#   make sdk             also build and install the SDK used by Vitis and utils
#   make sdcard DEV=/dev/sdX CONFIRM=yes
#                        write the image to an SD card (erases it) and grow the
#                        root partition to fill the card
#   make bootfiles BOOT=/media/$(USER)/boot
#                        copy only boot.bin and boot.scr to a mounted boot partition
#   make check           check utils/*.c and the edf/meta-user copies match
#   make clean           forget what has been done (EDF output is left alone)
#
# Settings (override on the command line, e.g. make EDF=/path/to/edf):

EDF      ?= ~/Xilinx/edf
VITIS    ?= ~/Xilinx/2026.2/Vitis
XSA      ?= $(CURDIR)/zybo2030_wrapper.xsa
MACHINE  ?= zybo2030
IMAGE    ?= core-image-minimal
SDK_DIR  ?= $(EDF)/sdk

SHELL    := /bin/bash
.SHELLFLAGS := -eo pipefail -c

LAYER      := $(CURDIR)/edf/meta-user
EDF_LAYER  := $(EDF)/sources/meta-user
DEPLOY     := $(EDF)/build/tmp/deploy/images/$(MACHINE)
WIC        := $(DEPLOY)/$(IMAGE)-$(MACHINE).rootfs.wic
LOCAL_CONF := $(EDF)/build/conf/local.conf
STAMPS     := $(CURDIR)/.make
SD_IMAGE   := $(CURDIR)/zybo2030-sd.wic

# Every file in the layer: a change to any of them rebuilds the image
LAYER_FILES := $(shell find $(LAYER) -type f)

# Programs kept in both utils/ and the layer (README step 4)
SHARED_SOURCES := ls_dump ms_dump hdmi_tpg chscope panelsw

# files/, jobs/ and utils/ are installed, with their subdirectories, in
# /usr/share/s360/files, /usr/share/s360/jobs and /usr/share/s360/utils by the
# s360-jobs recipe. They are the only copies; they are copied into the workspace
# layer (README step 4). SHARE_FILES lists the directories too, so that a
# deleted file is noticed
SHARE_DIRS  := files jobs utils
SHARE_FILES := $(shell find $(addprefix $(CURDIR)/,$(SHARE_DIRS)) -not -name '*~' 2>/dev/null)
SHARE_DEST  := $(EDF_LAYER)/recipes-apps/s360-jobs/files

# Lines the build needs in conf/local.conf (README step 6)
LOCAL_CONF_LINES := \
	'IMAGE_INSTALL:append = " axibram ls-dump ms-dump hdmi-tpg s360chan s360dev chscope channel-scope s360-jobs"' \
	'IMAGE_INSTALL:append = " panel-switches"' \
	'IMAGE_INSTALL:append = " panelsw"' \
	'IMAGE_INSTALL:append = " picocom"' \
	'IMAGE_INSTALL:append = " openssh"' \
	'IMAGE_INSTALL:append = " ser2net"' \
	'IMAGE_FSTYPES:append = " wic"' \
	'ROOT_PARTNUM:pn-u-boot-xlnx-scr = "2"' \
	'DEFAULT_UBOOT_XLNX_BOOT_SCR:pn-u-boot-xlnx-scr = "xilinx-default-sd.cmd"'

# Run a command in the EDF build environment (it must be sourced in each shell)
EDF_ENV := cd $(EDF) && source ./edf-init-build-env >/dev/null &&

.PHONY: all image sdk sdcard bootfiles check clean help

all: image

help:
	@sed -n '2,20p' $(firstword $(MAKEFILE_LIST)) | sed 's/^# \{0,1\}//'

image: $(SD_IMAGE)
	@echo "SD card image: $(SD_IMAGE) -> $$(readlink -f $(SD_IMAGE))"

# --- Checks -------------------------------------------------------------------

check:
	@test -f $(XSA) || { echo "No hardware export: $(XSA) (README step 1)"; exit 1; }
	@test -f $(EDF)/edf-init-build-env || { echo "No EDF workspace at $(EDF) (README step 3)"; exit 1; }
	@test -x $(VITIS)/bin/sdtgen || { echo "No sdtgen in $(VITIS)/bin"; exit 1; }
	@ok=1; for p in $(SHARED_SOURCES); do \
	    l=$$(find $(LAYER) -name $$p.c); \
	    if ! cmp -s utils/$$p.c $$l; then echo "utils/$$p.c and $${l#$(CURDIR)/} differ"; ok=0; fi; \
	done; test $$ok = 1 || { echo "Make the copies the same (README step 4)"; exit 1; }

# --- Step 4: project layer ----------------------------------------------------

# Copy edf/meta-user into the EDF workspace (the repo copy is the master), then
# files/, jobs/ and utils/ into the s360-jobs recipe
$(STAMPS)/layer: $(LAYER_FILES) $(SHARE_FILES) | $(STAMPS) check
	rsync -a --delete $(LAYER)/ $(EDF_LAYER)/
	for d in $(SHARE_DIRS); do \
	    mkdir -p $(SHARE_DEST)/$$d; \
	    if test -d $(CURDIR)/$$d; then rsync -a --delete --exclude='*~' $(CURDIR)/$$d/ $(SHARE_DEST)/$$d/; fi; \
	done
	@touch $@

# --- Step 5: machine from the XSA ---------------------------------------------

$(EDF)/sdt/system-top.dts: $(XSA) | check
	$(VITIS)/bin/sdtgen -xsa $(XSA) -dir $(EDF)/sdt -force true

$(STAMPS)/machine: $(EDF)/sdt/system-top.dts $(STAMPS)/layer | $(STAMPS)
	@# --force: gen-machine-conf's own change check misses a new SDT and keeps
	@# the old conf/dts (the Linux device tree); this rule only runs on a change
	cp $(LOCAL_CONF) $(STAMPS)/local.conf.bak
	$(EDF_ENV) gen-machine-conf parse-sdt --hw-description $(EDF)/sdt \
	    -c conf -l conf/local.conf --machine-name $(MACHINE) --force
	@# --force appends another MACHINE block to local.conf; keep the original
	@if grep -q '^MACHINE = "$(MACHINE)"' $(STAMPS)/local.conf.bak; then cp $(STAMPS)/local.conf.bak $(LOCAL_CONF); fi
	$(EDF_ENV) { bitbake-layers show-layers | grep -q 'sources/meta-user' \
	    || bitbake-layers add-layer ../sources/meta-user; }
	@touch $@

# --- Step 6: local.conf -------------------------------------------------------

# Add any missing lines; gen-machine-conf maintains the MACHINE line. Rechecked
# when the Makefile (LOCAL_CONF_LINES) changes
$(STAMPS)/localconf: $(STAMPS)/machine $(firstword $(MAKEFILE_LIST)) | $(STAMPS)
	@for l in $(LOCAL_CONF_LINES); do \
	    grep -qxF "$$l" $(LOCAL_CONF) || { echo "local.conf += $$l"; echo "$$l" >> $(LOCAL_CONF); }; \
	done
	@touch $@

# --- Step 7: build ------------------------------------------------------------

# BOOT.bin (FSBL + bitstream + U-Boot), kernel, device tree, rootfs, boot.scr and
# the .wic. bitbake only rebuilds what has changed.
$(SD_IMAGE): $(STAMPS)/localconf $(STAMPS)/layer $(XSA)
	$(EDF_ENV) bitbake xilinx-bootbin $(IMAGE)
	ln -sfn $(WIC) $@

sdk: $(STAMPS)/sdk

$(STAMPS)/sdk: $(SD_IMAGE)
	$(EDF_ENV) bitbake $(IMAGE) -c populate_sdk
	sh $$(ls -t $(EDF)/build/tmp/deploy/sdk/*-toolchain-*.sh | head -1) -y -d $(SDK_DIR)
	@touch $@

# --- Step 8: SD card ----------------------------------------------------------

# Write the whole card. Refuses anything that is not a removable USB disk.
# The card is checked before the image is built.
.PHONY: sdcard-check
sdcard-check:
	@test -n "$(DEV)" || { echo "Give the card device: make sdcard DEV=/dev/sdX CONFIRM=yes"; exit 1; }
	@test -b "$(DEV)" || { echo "$(DEV) is not a block device"; exit 1; }
	@test "$$(lsblk -dno TYPE $(DEV))" = disk || { echo "$(DEV) is not a whole disk"; exit 1; }
	@test "$$(lsblk -dno RM $(DEV) | tr -d ' ')" = 1 -o "$$(lsblk -dno TRAN $(DEV))" = usb \
	    || { echo "$(DEV) is not a removable or USB disk; refusing"; exit 1; }
	@lsblk -o NAME,SIZE,TRAN,MODEL,MOUNTPOINTS $(DEV)
	@test "$(CONFIRM)" = yes || { echo "This erases $(DEV). Run again with CONFIRM=yes"; exit 1; }

sdcard: sdcard-check
	$(MAKE) --no-print-directory image
	-udisksctl unmount -b $(DEV)1 2>/dev/null; udisksctl unmount -b $(DEV)2 2>/dev/null; true
	sudo dd if=$(SD_IMAGE) of=$(DEV) bs=4M conv=fsync status=progress
	sudo partprobe $(DEV) || true
	sudo parted -s $(DEV) resizepart 2 100%
	sudo e2fsck -fy $(DEV)2 || test $$? -le 1
	sudo resize2fs $(DEV)2
	sync
	@echo "SD card written: $(DEV)"

# Update only the boot files on a card that already has this image
bootfiles: $(SD_IMAGE)
	@test -n "$(BOOT)" -a -d "$(BOOT)" || { echo "Give the mounted boot partition: make bootfiles BOOT=/media/$$USER/boot"; exit 1; }
	cp $(DEPLOY)/boot.bin $(DEPLOY)/boot.scr $(BOOT)/
	sync
	@echo "Updated boot.bin and boot.scr in $(BOOT)"

# --- Housekeeping -------------------------------------------------------------

$(STAMPS):
	mkdir -p $@

clean:
	rm -rf $(STAMPS) $(SD_IMAGE)
