#!/bin/sh
#
# Starkfin (NER-899): Libmpv.xcframework comes prebuilt from the MPVUI release without a dSYM, so every
# App Store upload warned "The archive did not include a dSYM for the Libmpv.framework". This makes one
# from the shipped binary with dsymutil. Its UUID matches the binary, so the warning goes away and crash
# reports inside the player get function names (the release has no line-level debug info to give).
#
# Runs only when the build makes dSYMs (Release and archives). It never fails the build.

[ "${DEBUG_INFORMATION_FORMAT}" = "dwarf-with-dsym" ] || exit 0

binary="${BUILT_PRODUCTS_DIR}/Libmpv.framework/Libmpv"
[ -f "${binary}" ] || binary="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}/Libmpv.framework/Libmpv"

if [ ! -f "${binary}" ]; then
    echo "warning: Starkfin: Libmpv.framework not found, so no dSYM was made for it"
    exit 0
fi

dsym="${DWARF_DSYM_FOLDER_PATH}/Libmpv.framework.dSYM"
rm -rf "${dsym}"
# dsymutil warns about object files from the prebuilt library's own build; those are expected.
if xcrun dsymutil "${binary}" -o "${dsym}" > /dev/null 2>&1 && [ -d "${dsym}" ]; then
    echo "Starkfin: made ${dsym} ($(xcrun dwarfdump --uuid "${dsym}" | awk '{print $2}' | tr '\n' ' '))"
else
    echo "warning: Starkfin: dsymutil could not make a dSYM for Libmpv.framework"
fi
exit 0
