# shellcheck shell=sh

# sourced; the caller defines _mira_log LEVEL TEXT, with LEVEL msg or msg_warn

_mira_slot_mounted() {
  [ -r /proc/mounts ] || return 0
  while read -r _ _sw_mp _; do
    [ "$_sw_mp" = "$1" ] && return 0
  done < /proc/mounts
  return 1
}

# returns 0 when the other A/B slot may still need /var/swapfile or that cannot be checked, 1 when it does not
# sets MIRA_SWAPFILE_LEVEL (msg or msg_warn) and MIRA_SWAPFILE_WHY for a 0 return; mounts the other slot on $1 (default /mnt)
mira_other_slot_needs_swapfile() {
  _sw_m=${1:-/mnt}
  MIRA_SWAPFILE_LEVEL=msg_warn

  _sw_root=
  read -r _sw_cmd 2> /dev/null < /proc/cmdline
  for _sw_w in $_sw_cmd; do
    case $_sw_w in
      root=*) _sw_root=${_sw_w#root=} ;;
    esac
  done
  case $_sw_root in
    /dev/mmcblk0p14) _sw_other=/dev/mmcblk0p15 ;;
    /dev/mmcblk0p15) _sw_other=/dev/mmcblk0p14 ;;
    *)
      MIRA_SWAPFILE_WHY="cannot tell the active slot from root=$_sw_root"
      return 0
      ;;
  esac

  if ! mount -t ext4 -o ro,noload "$_sw_other" "$_sw_m" > /dev/null 2>&1; then
    MIRA_SWAPFILE_WHY="cannot read the other slot ($_sw_other)"
    return 0
  fi

  # grep exits 1 for no match and 2 for an error, so a missing fstab must not read as "no match"
  _sw_rc=2
  if [ -r "$_sw_m"/etc/fstab ]; then
    _sw_rc=0
    grep -qs '^[^#]*/var/swapfile' "$_sw_m"/etc/fstab || _sw_rc=$?
  fi

  if ! umount "$_sw_m" > /dev/null 2>&1; then
    umount -l "$_sw_m" > /dev/null 2>&1
    _mira_log msg_warn "umount of the other slot ($_sw_other) failed; tried umount -l"
    if _mira_slot_mounted "$_sw_m"; then
      MIRA_SWAPFILE_WHY="the other slot ($_sw_other) is still mounted"
      return 0
    fi
  fi

  case $_sw_rc in
    0)
      MIRA_SWAPFILE_LEVEL=msg
      MIRA_SWAPFILE_WHY="the other slot ($_sw_other) has no zram swap"
      return 0
      ;;
    1)
      MIRA_SWAPFILE_LEVEL=msg
      MIRA_SWAPFILE_WHY="the other slot ($_sw_other) does not name /var/swapfile"
      return 1
      ;;
    *)
      MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other)"
      return 0
      ;;
  esac
}
