#!/bin/sh

cp "$SCRIPTS_PATH"/firstboot.sh "$ROOTFS_PATH"/etc/runit/core-services/02a-firstboot.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/02a-firstboot.sh

cp "$SCRIPTS_PATH"/fsck-data.sh "$ROOTFS_PATH"/etc/runit/core-services/02b-fsck-data.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/02b-fsck-data.sh

cp "$SCRIPTS_PATH"/reclaim-swapfile.sh "$ROOTFS_PATH"/etc/runit/core-services/04b-reclaim-swapfile.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/04b-reclaim-swapfile.sh

sed -i '/msg "Mounting rootfs read-write..."/s/^/#/' "$ROOTFS_PATH"/etc/runit/core-services/03-filesystems.sh
sed -i '/LIBMOUNT_FORCE_MOUNT2=always mount -o remount,rw \//s/^/#/' "$ROOTFS_PATH"/etc/runit/core-services/03-filesystems.sh
