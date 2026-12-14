#!/bin/sh

cp "$SCRIPTS_PATH"/zram-swap.sh "$ROOTFS_PATH"/etc/runit/core-services/04a-zram-swap.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/04a-zram-swap.sh

cp "$SCRIPTS_PATH"/swapfile.sh "$ROOTFS_PATH"/etc/runit/core-services/04b-swapfile.sh
chmod +x "$ROOTFS_PATH"/etc/runit/core-services/04b-swapfile.sh

mkdir -p "$ROOTFS_PATH"/etc/sysctl.d
cat > "$ROOTFS_PATH"/etc/sysctl.d/30-zram.conf << EOF
# Swap is zram in front, /var/swapfile behind as overflow; anonymous pages cost a compress into RAM,
# file pages an eMMC re-read
vm.swappiness = 100
# Most swap-in comes from zram, which is random access, so readahead only wastes CPU and RAM
vm.page-cluster = 0
# Swap writes draw on this reserve and zram's pool can't use CMA; an emptied reserve gives
# "Write-error on swap-device". Runs with errors: 6/11 at the 2 MB default, 0/11 at 4 MB.
vm.min_free_kbytes = 4096
EOF
