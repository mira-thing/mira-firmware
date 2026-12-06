#!/bin/sh

cp "$SCRIPTS_PATH"/reset-data "$ROOTFS_PATH"/sbin/reset-data
cp "$SCRIPTS_PATH"/reset-settings "$ROOTFS_PATH"/sbin/reset-settings
cp "$SCRIPTS_PATH"/keep-data "$ROOTFS_PATH"/sbin/keep-data

mkdir -p "$ROOTFS_PATH"/usr/lib/mira
cp "$SCRIPTS_PATH"/swapfile-slot.sh "$ROOTFS_PATH"/usr/lib/mira/swapfile-slot.sh

chmod +x "$ROOTFS_PATH"/sbin/reset-data "$ROOTFS_PATH"/sbin/reset-settings "$ROOTFS_PATH"/sbin/keep-data
