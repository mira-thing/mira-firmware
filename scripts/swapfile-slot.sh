# shellcheck shell=sh
# shellcheck disable=SC2034 # MIRA_SWAPFILE_* are read by the caller

# Returns 1 when the other A/B slot's fstab does not name /var/swapfile, so the file can go.
# Else returns 0 and sets MIRA_SWAPFILE_WHY and MIRA_SWAPFILE_LEVEL (msg_warn if the check failed).
mira_other_slot_needs_swapfile() {
  MIRA_SWAPFILE_LEVEL=msg_warn

  # U-Boot sets root= before get_valid_slot can change the slot, so only a matching pair is trusted
  _sw_suffix=
  _sw_root=
  _sw_nsuffix=0
  _sw_nroot=0
  read -r _sw_cmd 2> /dev/null < "${MIRA_SWAPFILE_CMDLINE:-/proc/cmdline}"
  for _sw_w in $_sw_cmd; do
    case $_sw_w in
      androidboot.slot_suffix=*)
        _sw_suffix=${_sw_w#androidboot.slot_suffix=}
        _sw_nsuffix=$((_sw_nsuffix + 1))
        ;;
      root=*)
        _sw_root=${_sw_w#root=}
        _sw_nroot=$((_sw_nroot + 1))
        ;;
    esac
  done
  _sw_other=
  if [ "$_sw_nsuffix" -eq 1 ] && [ "$_sw_nroot" -eq 1 ]; then
    case $_sw_suffix:$_sw_root in
      _a:/dev/mmcblk0p14) _sw_other=/dev/system_b ;;
      _b:/dev/mmcblk0p15) _sw_other=/dev/system_a ;;
    esac
  fi
  if [ -z "$_sw_other" ]; then
    MIRA_SWAPFILE_WHY="cannot tell the booted slot (slot_suffix=${_sw_suffix} x${_sw_nsuffix}, root=${_sw_root} x${_sw_nroot})"
    return 0
  fi

  if ! command -v debugfs > /dev/null 2>&1; then
    MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other): debugfs not found"
    return 0
  fi
  if ! _sw_tmp=$(mktemp "${MIRA_SWAPFILE_RUNDIR:-/run}/mira-swapfile.XXXXXX" 2> /dev/null); then
    MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other): no temp file"
    return 0
  fi

  # debugfs exits 0 even when it fails, so anything on stderr besides its version banner is an error
  _sw_out=$(debugfs -R 'cat /etc/fstab' "$_sw_other" 2> "$_sw_tmp")
  _sw_rc=$?
  _sw_err=$(grep -v '^debugfs [0-9]' "$_sw_tmp")
  _sw_grc=$?
  rm -f -- "$_sw_tmp"
  if [ "$_sw_rc" -ne 0 ]; then
    MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other): debugfs exited $_sw_rc"
    return 0
  fi
  if [ "$_sw_grc" -ne 1 ]; then
    _sw_err=$(printf '%s\n' "${_sw_err:-stderr unreadable}" | head -n 1)
    MIRA_SWAPFILE_WHY="cannot read fstab on the other slot ($_sw_other): $_sw_err"
    return 0
  fi
  if ! printf '%s\n' "$_sw_out" | grep -qs '^/dev/data[[:space:]]'; then
    MIRA_SWAPFILE_WHY="the other slot ($_sw_other) did not yield a Mira fstab"
    return 0
  fi

  MIRA_SWAPFILE_LEVEL=msg
  if printf '%s\n' "$_sw_out" | grep -qs '^[^#]*/var/swapfile'; then
    MIRA_SWAPFILE_WHY="the other slot ($_sw_other) still uses /var/swapfile"
    return 0
  fi
  MIRA_SWAPFILE_WHY="the other slot ($_sw_other) does not use /var/swapfile"
  return 1
}
