# shellcheck shell=sh
# shellcheck disable=SC2034 # MIRA_SWAPFILE_* are read by the caller

# Returns 1 when the other A/B slot's fstab does not name /var/swapfile, so the file can go.
# Else returns 0 and sets MIRA_SWAPFILE_WHY and MIRA_SWAPFILE_LEVEL (msg_warn if the check failed).
mira_other_slot_needs_swapfile() {
  MIRA_SWAPFILE_LEVEL=msg_warn

  # U-Boot passes the booted slot; root= names mmcblk0p14/15, which have no device node here
  _sw_suffix=
  read -r _sw_cmd 2> /dev/null < /proc/cmdline
  for _sw_w in $_sw_cmd; do
    case $_sw_w in
      androidboot.slot_suffix=*) _sw_suffix=${_sw_w#androidboot.slot_suffix=} ;;
    esac
  done
  case $_sw_suffix in
    _a) _sw_other=/dev/system_b ;;
    _b) _sw_other=/dev/system_a ;;
    *)
      MIRA_SWAPFILE_WHY="cannot tell the booted slot (androidboot.slot_suffix=${_sw_suffix})"
      return 0
      ;;
  esac

  # debugfs exits 0 even when it fails, so anything on stderr besides its version banner is an error
  _sw_err=$(debugfs -R 'cat /etc/fstab' "$_sw_other" 2>&1 > /dev/null | grep -v '^debugfs [0-9]' | head -n 1)
  if [ -n "$_sw_err" ]; then
    MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other): $_sw_err"
    return 0
  fi

  MIRA_SWAPFILE_LEVEL=msg
  if debugfs -R 'cat /etc/fstab' "$_sw_other" 2> /dev/null | grep -qs '^[^#]*/var/swapfile'; then
    MIRA_SWAPFILE_WHY="the other slot ($_sw_other) still uses /var/swapfile"
    return 0
  fi
  MIRA_SWAPFILE_WHY="the other slot ($_sw_other) does not use /var/swapfile"
  return 1
}
