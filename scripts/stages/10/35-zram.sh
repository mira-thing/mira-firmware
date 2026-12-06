#!/bin/sh

cp "$SCRIPTS_PATH"/zram-swap.sh "$ROOTFS_PATH"/etc/runit/core-services/04a-zram-swap.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/04a-zram-swap.sh

mkdir -p "$ROOTFS_PATH"/etc/sysctl.d
cat > "$ROOTFS_PATH"/etc/sysctl.d/30-zram.conf << EOF
# Anonymous pages cost a compress into RAM; file pages cost an eMMC re-read
vm.swappiness = 100
# zram is random access, so swap-in readahead only wastes CPU and RAM
vm.page-cluster = 0
EOF
