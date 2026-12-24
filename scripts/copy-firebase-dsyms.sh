#!/bin/bash
# Copy UUID-matched dSYMs for the prebuilt Firebase frameworks that App Store
# Connect expects in the archive. These binaries ship without debug symbols, so
# Xcode does not create their dSYMs on its own.
set -euo pipefail

if [ "${ACTION:-}" != "install" ]; then
  exit 0
fi

if [ -z "${DWARF_DSYM_FOLDER_PATH:-}" ]; then
  echo "error: DWARF_DSYM_FOLDER_PATH is empty" >&2
  exit 1
fi

FRAMEWORKS_DIR="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"

copy_dsym() {
  local name="$1"
  local binary="${FRAMEWORKS_DIR}/${name}.framework/${name}"
  local output="${DWARF_DSYM_FOLDER_PATH}/${name}.framework.dSYM"

  if [ ! -f "$binary" ]; then
    echo "error: missing ${binary}" >&2
    exit 1
  fi

  dsymutil "$binary" -o "$output"
  echo "Wrote ${output}"
  dwarfdump -u "$output"
}

copy_dsym FirebaseFirestoreInternal
copy_dsym absl
