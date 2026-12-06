# shellcheck shell=sh

# delete the legacy /var/swapfile; sourced by /etc/runit/1, so it must never exit or fail the boot
_mira_reclaim_swapfile() (
  PATH=/usr/bin:/usr/sbin:/bin:/sbin
  _f=/var/swapfile

  _mira_log() {
    case $1 in
      msg_warn) _pri='<4>' ;;
      *) _pri='<6>' ;;
    esac
    { echo "${_pri}MIRA_SWAPFILE: $2" > /dev/kmsg; } 2> /dev/null
    if command -v "$1" > /dev/null 2>&1; then
      "$1" "MIRA_SWAPFILE: $2"
    else
      echo "MIRA_SWAPFILE: $2"
    fi
  }

  [ -e "$_f" ] || [ -L "$_f" ] || exit 0

  # without the data partition, /var is the read-only rootfs directory
  _rw=
  while read -r _ _mp _ _opts _; do
    [ "$_mp" = /var ] || continue
    case $_opts in
      rw | rw,*) _rw=1 ;;
      *) _rw= ;;
    esac
  done 2> /dev/null < /proc/mounts
  [ -n "$_rw" ] || {
    _mira_log msg "/var is not a mounted read-write filesystem; keeping $_f"
    exit 0
  }

  # any non-partition swap may be this file (or its inode under another path)
  _hdr=1
  _ok=
  while read -r _n _t _; do
    if [ -n "$_hdr" ]; then
      _hdr=
      case $_n in
        Filename) _ok=1 ;;
        *) break ;;
      esac
      continue
    fi
    case $_t in
      '' | partition) ;;
      *)
        _mira_log msg "a swap file is active; keeping $_f"
        exit 0
        ;;
    esac
  done 2> /dev/null < /proc/swaps
  [ -n "$_ok" ] || {
    _mira_log msg_warn "cannot read /proc/swaps; keeping $_f"
    exit 0
  }

  # the other slot may still boot (fallback or slot switch) and its fstab names this file
  _lib=/usr/lib/mira/swapfile-slot.sh
  [ -r "$_lib" ] || {
    _mira_log msg_warn "cannot load $_lib; keeping $_f"
    exit 0
  }
  # shellcheck source=swapfile-slot.sh
  . "$_lib"
  if mira_other_slot_needs_swapfile /mnt; then
    _mira_log "$MIRA_SWAPFILE_LEVEL" "$MIRA_SWAPFILE_WHY; keeping $_f"
    exit 0
  fi

  if rm -f -- "$_f" 2> /dev/null; then
    _mira_log msg "deleted legacy $_f"
  else
    _mira_log msg_warn "cannot delete $_f; continuing"
  fi
)

_mira_reclaim_swapfile || :
unset -f _mira_reclaim_swapfile
