#!/bin/sh

# Kill the voice helpers before memory pressure stalls the UI
xbps-install -r "$ROOTFS_PATH" -y earlyoom

# Overwrites the package's run and log/run
cp -a "$SCRIPTS_PATH"/services/earlyoom "$ROOTFS_PATH"/etc/sv/

DEFAULT_SERVICES="${DEFAULT_SERVICES} earlyoom"
