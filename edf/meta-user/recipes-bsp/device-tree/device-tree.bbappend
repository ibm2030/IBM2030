FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Include system-user.dtsi (axi1/axi2 aliases) in the generated device tree.
# EXTRA_DT_INCLUDE_FILES also adds the file to SRC_URI.
EXTRA_DT_INCLUDE_FILES:append = " system-user.dtsi"
