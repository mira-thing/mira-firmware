# shellcheck shell=sh

# zram swap; sourced by /etc/runit/1, so it must never exit or fail the boot
_mira_zram_swap() (
  PATH=/usr/bin:/usr/sbin:/bin:/sbin
  _z=/sys/block/zram0

  _mira_log() {
    case $1 in
      msg_warn) _pri='<4>' ;;
      *) _pri='<6>' ;;
    esac
    { echo "${_pri}MIRA_ZRAM: $2" > /dev/kmsg; } 2> /dev/null
    if command -v "$1" > /dev/null 2>&1; then
      "$1" "MIRA_ZRAM: $2"
    else
      echo "MIRA_ZRAM: $2"
    fi
  }

  _mira_fail() {
    grep -q '^/dev/zram0 ' /proc/swaps 2> /dev/null && swapoff /dev/zram0 > /dev/null 2>&1
    { echo 1 > "$_z/reset"; } 2> /dev/null
    _mira_log msg_warn "setup failed: $1; continuing without swap"
    exit 0
  }

  if [ ! -d "$_z" ]; then
    cat /sys/class/zram-control/hot_add > /dev/null 2>&1
    [ -d "$_z" ] || _mira_fail "no zram0 device"
  fi

  if grep -q '^/dev/zram0 ' /proc/swaps 2> /dev/null; then
    _mira_log msg "zram0 already active"
    exit 0
  fi

  _ds=$(cat "$_z/disksize" 2> /dev/null)
  if [ "$_ds" != 0 ]; then
    { echo 1 > "$_z/reset"; } 2> /dev/null || _mira_fail "cannot reset zram0"
  fi

  # zram's pool can't use CMA (memory the boot DTB reserves for display and GPU), so size swap
  # from the RAM outside it
  _mt=
  _cma=0
  while read -r _k _v _; do
    case $_k in
      MemTotal:) _mt=$_v ;;
      CmaTotal:) _cma=$_v ;;
    esac
  done < /proc/meminfo
  case $_mt in
    '' | *[!0-9]* | 0) _mira_fail "cannot read MemTotal" ;;
  esac

  # lzo is the 4.9 default; prefer lz4 if a rebuilt kernel offers it
  _algs=$(tr -d '[]' < "$_z/comp_algorithm" 2> /dev/null | tr -s '[:space:]' ' ')
  _alg=
  for _a in lz4 lzo-rle lzo; do
    case " $_algs " in
      *" $_a "*)
        _alg=$_a
        break
        ;;
    esac
  done
  if [ -n "$_alg" ]; then
    { echo "$_alg" > "$_z/comp_algorithm"; } 2> /dev/null || _mira_fail "cannot set algorithm ${_alg}"
  else
    _alg=default
  fi

  # Half of that RAM; full and compressed ~1.7x as under load, it takes about a third.
  # No mem_limit: at the limit every swap write fails while the kernel still sees free swap.
  _disk=$(((_mt - _cma) / 2))K
  { echo "$_disk" > "$_z/disksize"; } 2> /dev/null || _mira_fail "cannot set disksize ${_disk}"

  [ -b /dev/zram0 ] || _mira_fail "/dev/zram0 missing"
  mkswap /dev/zram0 > /dev/null 2>&1 || _mira_fail "mkswap failed"
  swapon -p 100 /dev/zram0 > /dev/null 2>&1 || _mira_fail "swapon failed"

  _mira_log msg "swap on /dev/zram0 algorithm=${_alg} disksize=${_disk} (half of MemTotal ${_mt}K - CmaTotal ${_cma}K) priority=100"
)

_mira_zram_swap || :
unset -f _mira_zram_swap
