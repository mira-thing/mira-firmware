#!/bin/sh

# runs scripts/zram-swap.sh and scripts/swapfile.sh against a fake sysfs, /proc and /var
# usage: dash tests/swap.sh

ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT INT TERM
mkdir "$T/bin"

# dash is /bin/sh on the device; fall back to sh where it is not installed
if command -v dash > /dev/null 2>&1; then
  SUT_SH=dash
else
  SUT_SH='sh'
fi

# every stub logs "name argv" to $W/calls; "$W/fail.<name>" holds how many calls should still fail
stub_head() {
  sed "s/@NAME@/$1/g" << 'EOF'
#!/bin/sh
echo "@NAME@ $*" >> "$W/calls"
if [ -f "$W/fail.@NAME@" ]; then
  n=$(cat "$W/fail.@NAME@")
  if [ "$n" -gt 0 ]; then
    echo $((n - 1)) > "$W/fail.@NAME@"
    exit 1
  fi
fi
EOF
}

for s in mkswap swapon chown; do
  stub_head "$s" > "$T/bin/$s"
done
{
  stub_head fallocate
  cat << 'EOF'
dd if=/dev/zero of="$3" bs=1048576 count="${2%M}" 2> /dev/null
EOF
} > "$T/bin/fallocate"
{
  stub_head df
  cat << 'EOF'
echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
echo "fake 2000000 1000 $(cat "$W/df.avail") 1% /var"
EOF
} > "$T/bin/df"
chmod +x "$T"/bin/*

# per-case fixtures under a fresh $W
setup() {
  W=$(mktemp -d "$T/case.XXXXXX")
  export W
  mkdir "$W/var" "$W/zram"
  : > "$W/calls"
  : > "$W/kmsg"
  : > "$W/zdev"
  echo 0 > "$W/zram/disksize"
  echo '[lzo] lz4' > "$W/zram/comp_algorithm"
  printf 'MemTotal:         488000 kB\nCmaTotal:          52000 kB\n' > "$W/meminfo"
  printf '/dev/data %s ext4 rw,noatime 0 0\n' "$W/var" > "$W/mounts"
  printf 'Filename\t\t\t\tType\t\tSize\tUsed\tPriority\n/dev/zram0 partition 111000 0 100\n' > "$W/swaps"
  echo 1000000 > "$W/df.avail"
  MIRA_SWAP_TEST=1
  MIRA_SWAP_TEST_PATH=$T/bin
  MIRA_SWAP_KMSG=$W/kmsg
  MIRA_SWAP_PROC_SWAPS=$W/swaps
  MIRA_SWAP_PROC_MOUNTS=$W/mounts
  MIRA_SWAP_MEMINFO=$W/meminfo
  MIRA_SWAP_VAR=$W/var
  MIRA_ZRAM_SYSFS=$W/zram
  MIRA_ZRAM_DEV=$W/zdev
  MIRA_SWAPFILE_MB=1
  export MIRA_SWAP_TEST MIRA_SWAP_TEST_PATH MIRA_SWAP_KMSG MIRA_SWAP_PROC_SWAPS MIRA_SWAP_PROC_MOUNTS \
    MIRA_SWAP_MEMINFO MIRA_SWAP_VAR MIRA_ZRAM_SYSFS MIRA_ZRAM_DEV MIRA_SWAPFILE_MB
}

run_sut() {
  "$SUT_SH" -c ". '$ROOT/scripts/$1'" > "$W/out" 2>&1
  RC=$?
}

# mkfile PATH KIB MODE
mkfile() {
  dd if=/dev/zero of="$1" bs=1024 count="$2" 2> /dev/null
  chmod "$3" "$1"
}

# shellcheck disable=SC2012 # ls is the portable way to read mode, size and inode
ls_field() { # N PATH
  ls -ln "$2" | {
    read -r a b c d e _
    case $1 in
      1) echo "$a" | sed 's/[@+.]$//' ;;
      5) echo "$e" ;;
    esac
    : "$b$c$d"
  }
}
mode() { ls_field 1 "$1"; }
size() { ls_field 5 "$1"; }
# shellcheck disable=SC2012
inode() { ls -i "$1" | {
  read -r i _
  echo "$i"
}; }
calls() { grep -c "$1" "$W/calls"; }
not() { ! "$@"; }

# need DESCRIPTION COMMAND...
need() {
  _d=$1
  shift
  "$@" || {
    echo "  assertion failed: $_d" >&2
    return 1
  }
}

SWAPFILE_MIB=1048576

t_Z1() {
  setup
  run_sut zram-swap.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "disksize is a quarter of MemTotal - CmaTotal" test "$(cat "$W/zram/disksize")" = 109000K || return 1
  need "swapon -p 100 on the device" grep -qx "swapon -p 100 $W/zdev" "$W/calls" || return 1
  need "no mem_limit write" test ! -e "$W/zram/mem_limit" || return 1
}

t_Z2() {
  setup
  printf 'MemTotal:         400000 kB\n' > "$W/meminfo"
  run_sut zram-swap.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "disksize is MemTotal/4" test "$(cat "$W/zram/disksize")" = 100000K || return 1
  need "swapon ran" test "$(calls '^swapon')" = 1 || return 1
}

t_Z3() {
  setup
  printf 'MemTotal:         lots kB\n' > "$W/meminfo"
  run_sut zram-swap.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "no swapon" test "$(calls '^swapon')" = 0 || return 1
  need "warning in kmsg" grep -q '^<4>MIRA_ZRAM:' "$W/kmsg" || return 1
}

t_S1() {
  setup
  printf '/dev/data %s ext4 ro,noatime 0 0\n' "$W/var" > "$W/mounts"
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "no file" test ! -e "$W/var/swapfile" || return 1
  need "no stub ran" test ! -s "$W/calls" || return 1
}

t_S2() {
  setup
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "target size" test "$(size "$W/var/swapfile")" = "$SWAPFILE_MIB" || return 1
  need "mode 600" test "$(mode "$W/var/swapfile")" = -rw------- || return 1
  need "mkswap on the temp path" grep -qx "mkswap $W/var/swapfile.mira-tmp" "$W/calls" || return 1
  need "swapon -p 10" grep -qx "swapon -p 10 $W/var/swapfile" "$W/calls" || return 1
  need "no temp file" test ! -e "$W/var/swapfile.mira-tmp" || return 1
}

t_S3() {
  setup
  printf 'precious' > "$W/victim"
  chmod 644 "$W/victim"
  ln -s "$W/victim" "$W/var/swapfile"
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "victim bytes" test "$(cat "$W/victim")" = precious || return 1
  need "victim mode" test "$(mode "$W/victim")" = -rw-r--r-- || return 1
  need "symlink kept" test -L "$W/var/swapfile" || return 1
  need "no swapon" test "$(calls '^swapon')" = 0 || return 1
  need "no mkswap" test "$(calls '^mkswap')" = 0 || return 1
}

t_S4() {
  setup
  mkfile "$W/var/swapfile" 1024 644
  _i=$(inode "$W/var/swapfile")
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "same inode" test "$(inode "$W/var/swapfile")" = "$_i" || return 1
  need "mode 600" test "$(mode "$W/var/swapfile")" = -rw------- || return 1
  need "no mkswap" test "$(calls '^mkswap')" = 0 || return 1
  need "swapon -p 10" grep -qx "swapon -p 10 $W/var/swapfile" "$W/calls" || return 1
}

t_S5() {
  setup
  mkfile "$W/var/swapfile" 512 600
  _i=$(inode "$W/var/swapfile")
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "target size" test "$(size "$W/var/swapfile")" = "$SWAPFILE_MIB" || return 1
  need "replaced by rename" test "$(inode "$W/var/swapfile")" != "$_i" || return 1
  need "mkswap on the temp path" grep -qx "mkswap $W/var/swapfile.mira-tmp" "$W/calls" || return 1
  need "swapon ran" grep -qx "swapon -p 10 $W/var/swapfile" "$W/calls" || return 1
  need "no temp file" test ! -e "$W/var/swapfile.mira-tmp" || return 1
}

t_S6() {
  setup
  mkfile "$W/var/swapfile" 512 600
  _i=$(inode "$W/var/swapfile")
  echo 1000 > "$W/df.avail"
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "same inode" test "$(inode "$W/var/swapfile")" = "$_i" || return 1
  need "same size" test "$(size "$W/var/swapfile")" = 524288 || return 1
  need "nothing built" test "$(calls '^fallocate')" = 0 || return 1
  need "swapon ran" grep -qx "swapon -p 10 $W/var/swapfile" "$W/calls" || return 1
}

t_S7() {
  setup
  mkfile "$W/var/swapfile" 512 644
  _i=$(inode "$W/var/swapfile")
  printf '%s/swapfile file 512 0 10\n' "$W/var" >> "$W/swaps"
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "same inode" test "$(inode "$W/var/swapfile")" = "$_i" || return 1
  need "mode untouched" test "$(mode "$W/var/swapfile")" = -rw-r--r-- || return 1
  need "no mkswap, swapon or chown" test ! -s "$W/calls" || return 1
}

t_S8() {
  setup
  mkfile "$W/var/swapfile" 1024 600
  _i=$(inode "$W/var/swapfile")
  echo 1 > "$W/fail.swapon"
  run_sut swapfile.sh
  need "once: exit 0" test "$RC" = 0 || return 1
  need "once: rebuilt" test "$(inode "$W/var/swapfile")" != "$_i" || return 1
  need "once: one mkswap" test "$(calls '^mkswap')" = 1 || return 1
  need "once: swapon twice" test "$(calls '^swapon')" = 2 || return 1
  need "once: no warning" not grep -q '^<4>' "$W/kmsg" || return 1

  setup
  mkfile "$W/var/swapfile" 1024 600
  echo 99 > "$W/fail.swapon"
  run_sut swapfile.sh
  need "twice: exit 0" test "$RC" = 0 || return 1
  need "twice: swapon exactly twice" test "$(calls '^swapon')" = 2 || return 1
  need "twice: warning in kmsg" grep -q '^<4>MIRA_SWAPFILE:' "$W/kmsg" || return 1
}

t_S9() {
  setup
  mkfile "$W/var/swapfile" 1024 600
  mkfile "$W/var/swapfile.mira-tmp" 64 600
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "stale temp gone" test ! -e "$W/var/swapfile.mira-tmp" || return 1
}

# the file survives every outcome; the prep functions set up one scenario each
p_ro() { printf '/dev/data %s ext4 ro 0 0\n' "$W/var" > "$W/mounts"; }
p_right() { :; }
p_active() { printf '%s/swapfile file 1024 0 10\n' "$W/var" >> "$W/swaps"; }
p_small() { mkfile "$W/var/swapfile" 512 600; }
p_small_nospace() {
  mkfile "$W/var/swapfile" 512 600
  echo 1000 > "$W/df.avail"
}
p_small_mkswap_fails() {
  mkfile "$W/var/swapfile" 512 600
  echo 99 > "$W/fail.mkswap"
}
p_small_fallocate_fails() {
  mkfile "$W/var/swapfile" 512 600
  echo 99 > "$W/fail.fallocate"
}
p_swapon_fails_once() { echo 1 > "$W/fail.swapon"; }
p_swapon_fails_twice() { echo 99 > "$W/fail.swapon"; }
p_chown_fails() { echo 99 > "$W/fail.chown"; }
p_symlink() {
  : > "$W/victim"
  rm -f "$W/var/swapfile"
  ln -s "$W/victim" "$W/var/swapfile"
}
p_dir() {
  rm -f "$W/var/swapfile"
  mkdir "$W/var/swapfile"
}

t_S10() {
  for _p in ro right active small small_nospace small_mkswap_fails small_fallocate_fails \
    swapon_fails_once swapon_fails_twice chown_fails symlink dir; do
    setup
    case $_p in
      small* | symlink | dir) ;;
      *) mkfile "$W/var/swapfile" 1024 600 ;;
    esac
    "p_$_p"
    run_sut swapfile.sh
    need "$_p: exit 0" test "$RC" = 0 || return 1
    need "$_p: file still there" test -e "$W/var/swapfile" || return 1
  done
}

t_S11() {
  setup
  mkfile "$W/var/swapfile" 1024 644
  echo 99 > "$W/fail.chown"
  run_sut swapfile.sh
  need "exit 0" test "$RC" = 0 || return 1
  need "no swapon on a file that is not locked down" test "$(calls '^swapon')" = 0 || return 1
  need "warning in kmsg" grep -q '^<4>MIRA_SWAPFILE:' "$W/kmsg" || return 1
}

# without MIRA_SWAP_TEST=1 the overrides, including a stub PATH, are ignored
t_G1() {
  # the scripts fall back to the real /sys, /proc and /var, which root could modify
  [ "$(id -u)" != 0 ] || return 77
  setup
  unset MIRA_SWAP_TEST
  echo 1 > "$W/zram/reset"
  run_sut zram-swap.sh
  need "zram: exit 0" test "$RC" = 0 || return 1
  run_sut swapfile.sh
  need "swapfile: exit 0" test "$RC" = 0 || return 1
  need "no stub ran" test ! -s "$W/calls" || return 1
  need "override kmsg untouched" test ! -s "$W/kmsg" || return 1
  need "override disksize untouched" test "$(cat "$W/zram/disksize")" = 0 || return 1
  need "override var untouched" test -z "$(ls -A "$W/var")" || return 1
}

rc=0
for _c in Z1 Z2 Z3 S1 S2 S3 S4 S5 S6 S7 S8 S9 S10 S11 G1; do
  (
    "t_$_c"
  )
  case $? in
    0) echo "ok $_c" ;;
    77) echo "skip $_c" ;;
    *)
      echo "FAIL $_c"
      rc=1
      ;;
  esac
done
exit $rc
