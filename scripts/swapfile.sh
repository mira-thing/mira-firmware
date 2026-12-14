# shellcheck shell=sh

# eMMC swapfile behind zram; sourced by /etc/runit/1, so it must never exit or fail the boot
_mira_swapfile() (
  # The kernel passes unrecognised cmdline KEY=value pairs to /etc/runit/1, so honour MIRA_*
  # overrides only under MIRA_SWAP_TEST=1
  umask 077
  if [ "${MIRA_SWAP_TEST:-}" = 1 ]; then
    PATH=${MIRA_SWAP_TEST_PATH:+${MIRA_SWAP_TEST_PATH}:}/usr/bin:/usr/sbin:/bin:/sbin
    _var=${MIRA_SWAP_VAR:-/var}
    _mounts=${MIRA_SWAP_PROC_MOUNTS:-/proc/mounts}
    _swaps=${MIRA_SWAP_PROC_SWAPS:-/proc/swaps}
    _kmsg=${MIRA_SWAP_KMSG:-/dev/kmsg}
    _mb=${MIRA_SWAPFILE_MB:-384}
  else
    PATH=/usr/bin:/usr/sbin:/bin:/sbin
    _var=/var
    _mounts=/proc/mounts
    _swaps=/proc/swaps
    _kmsg=/dev/kmsg
    _mb=384
  fi
  case $_mb in
    '' | *[!0-9]* | 0) _mb=384 ;;
  esac
  _f=${_var}/swapfile
  _tmp=${_var}/swapfile.mira-tmp
  _want=$((_mb * 1048576))

  _mira_log() {
    case $1 in
      msg_warn) _pri='<4>' ;;
      *) _pri='<6>' ;;
    esac
    { echo "${_pri}MIRA_SWAPFILE: $2" >> "$_kmsg"; } 2> /dev/null
    if command -v "$1" > /dev/null 2>&1; then
      "$1" "MIRA_SWAPFILE: $2"
    else
      echo "MIRA_SWAPFILE: $2"
    fi
  }

  # 0 = $_f is a fresh swap area, 2 = not enough free space, 1 = anything else
  _mira_build() {
    _avail=$(df -Pk "$_var" 2> /dev/null | {
      read -r _
      read -r _ _ _ _a _
      echo "$_a"
    })
    case $_avail in
      '' | *[!0-9]*) return 1 ;;
    esac
    [ "$_avail" -ge $(((_mb + 64) * 1024)) ] || return 2
    if fallocate -l "${_mb}M" "$_tmp" > /dev/null 2>&1 &&
      chmod 600 "$_tmp" && chown 0:0 "$_tmp" &&
      mkswap "$_tmp" > /dev/null 2>&1 &&
      mv -f "$_tmp" "$_f"; then
      return 0
    fi
    rm -f -- "$_tmp"
    return 1
  }

  # without the data partition, /var is the read-only rootfs directory
  _rw=
  while read -r _ _mp _ _opts _; do
    [ "$_mp" = "$_var" ] || continue
    case $_opts in
      rw | rw,*) _rw=1 ;;
      *) _rw= ;;
    esac
  done 2> /dev/null < "$_mounts"
  [ -n "$_rw" ] || {
    _mira_log msg "${_var} is not a mounted read-write filesystem; zram only"
    exit 0
  }

  _active=$(cat "$_swaps" 2> /dev/null)
  [ -n "$_active" ] || {
    _mira_log msg_warn "cannot read ${_swaps}; skipping swapfile"
    exit 0
  }
  if printf '%s\n' "$_active" | grep -q "^${_f}[[:space:]]"; then
    _mira_log msg "${_f} already active"
    exit 0
  fi

  # a power cut mid-create; never a swap target
  rm -f -- "$_tmp"

  # keeps mkswap and chmod from being aimed at another file
  if [ -L "$_f" ] || { [ -e "$_f" ] && [ ! -f "$_f" ]; }; then
    _mira_log msg_warn "${_f} is not a regular file; leaving it alone"
    exit 0
  fi

  _created=
  if [ -e "$_f" ]; then
    # shellcheck disable=SC2012 # find has no portable size output, and the name is ours
    _cur=$(ls -ln -- "$_f" 2> /dev/null | {
      read -r _ _ _ _ _s _
      echo "$_s"
    })
    if [ "$_cur" != "$_want" ]; then
      _mira_build
      case $? in
        0) _created=1 ;;
        2) _mira_log msg_warn "not enough free space to resize ${_f} to ${_mb}M; keeping it" ;;
        *) _mira_log msg_warn "cannot resize ${_f} to ${_mb}M; keeping it" ;;
      esac
    fi
  else
    _mira_build || {
      _mira_log msg_warn "cannot create ${_f} (${_mb}M); zram only"
      exit 0
    }
    _created=1
  fi

  # it holds process memory
  if ! chmod 600 "$_f" || ! chown 0:0 "$_f"; then
    _mira_log msg_warn "cannot restrict ${_f} to root; zram only"
    exit 0
  fi

  if ! swapon -p 10 "$_f" > /dev/null 2>&1; then
    # bad signature or holes; a file built this run was just made, so retrying can't help
    if [ -n "$_created" ] || ! _mira_build || ! swapon -p 10 "$_f" > /dev/null 2>&1; then
      _mira_log msg_warn "swapon ${_f} failed; zram only"
      exit 0
    fi
  fi

  _mira_log msg "swap on ${_f} size=${_mb}M priority=10"
)

_mira_swapfile || :
unset -f _mira_swapfile
