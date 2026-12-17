#!/bin/bash
# Configure a TemuCore (Waveshare CM5-HMI-BOX-B running the Limelight SystemCore CM5 beta image).
# Runs ON the TemuCore and does sections 5 and 7.1 of the guide (README.md, docs/).
# Safe to run again: anything already done is skipped.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: sudo ./install.sh [--format-nvme DEVICE] [--root DIR]

Configures this TemuCore (sections 5 and 7.1 of the guide):
  - remounts / read-write
  - NVMe log drive mount unit (home-systemcore-logs.mount)
  - can_s0 udev rule and the limelight_canbusprocess.service override
  - eth0 static address, DHCP server, wlan0<->eth0 forwarding, avahi reflector

Every file it changes is first backed up to <file>.orig-temucore (an existing backup is
kept). It doesn't touch the boot configuration (section 3) and doesn't reboot.

Options:
  --format-nvme DEVICE  Partition and format DEVICE (e.g. /dev/nvme0n1) as the
                        systemcore-logs drive. ERASES IT. Skipped if its first partition
                        is already labelled systemcore-logs.
  --root DIR            For testing: edit files under DIR instead of /, and only print
                        commands that would change the running system.
  -h, --help            Show this help.
EOF
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=""
dry_run=0
nvme_dev=""

while (($#)); do
  case "$1" in
    --format-nvme)
      [[ $# -ge 2 ]] || { echo "--format-nvme needs a device, e.g. /dev/nvme0n1" >&2; exit 2; }
      nvme_dev=$2
      shift 2
      ;;
    --root)
      [[ $# -ge 2 ]] || { echo "--root needs a directory" >&2; exit 2; }
      root=$(cd "$2" && pwd)
      dry_run=1
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

log() { printf '==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }

# Runs a command that changes the running system, or prints it with --root.
run() {
  if ((dry_run)); then
    printf '    [dry run] %s\n' "$*"
  else
    "$@"
  fi
}

# Backs up an existing file to <file>.orig-temucore, unless a backup already exists.
backup() {
  local f=$1
  if [[ -e $f && ! -e $f.orig-temucore ]]; then
    cp -p "$f" "$f.orig-temucore"
    note "backed up $f to $f.orig-temucore"
  fi
}

changed_units=0

# Installs a file from this repo's etc/ tree at the same path under /. Returns 0 if it changed.
install_file() {
  local rel=$1 src="$here/$1" dst="$root/$1"
  if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
    note "unchanged: /$rel"
    return 1
  fi
  backup "$dst"
  install -D -m 644 "$src" "$dst"
  note "installed: /$rel"
  return 0
}

install_unit_file() {
  if install_file "$1"; then changed_units=1; fi
}

daemon_reload() {
  if ((changed_units)); then
    run systemctl daemon-reload
    changed_units=0
  fi
}

if ((!dry_run)) && ((EUID != 0)); then
  echo "Run this as root: sudo $0 $*" >&2
  exit 1
fi

# --- 5.1 Make the root filesystem writable -------------------------------------------------
log "5.1 Remounting / read-write"
run mount -o remount,rw /

# --- 5.2 Format and mount the NVMe log drive -----------------------------------------------
log "5.2 NVMe log drive"
label=systemcore-logs
if [[ -n $nvme_dev ]]; then
  [[ -b $nvme_dev ]] || { echo "Not a block device: $nvme_dev" >&2; exit 1; }
  if [[ $nvme_dev =~ [0-9]$ ]]; then part=${nvme_dev}p1; else part=${nvme_dev}1; fi
  if [[ -b $part && "$(blkid -s LABEL -o value "$part" 2>/dev/null || true)" == "$label" ]]; then
    note "$part is already labelled $label; not formatting"
  else
    mounts=$(lsblk -nro MOUNTPOINT "$nvme_dev") || { echo "lsblk failed on $nvme_dev" >&2; exit 1; }
    if [[ -n ${mounts//[[:space:]]/} ]]; then
      echo "$nvme_dev has mounted partitions; unmount them first. Not formatting." >&2
      exit 1
    fi
    warn "erasing $nvme_dev and formatting it as $label"
    lsblk -o NAME,SIZE,MODEL "$nvme_dev"
    if ((dry_run)); then
      run sfdisk --label gpt "$nvme_dev" "<<< ',,L'"
    else
      echo ',,L' | sfdisk --label gpt "$nvme_dev"
      udevadm settle
    fi
    run mkfs.ext4 -F -L "$label" "$part"
    run udevadm settle
  fi
fi

install_unit_file etc/systemd/system/home-systemcore-logs.mount
daemon_reload
run systemctl enable home-systemcore-logs.mount
logs_dir=/home/systemcore/logs
if ((dry_run)); then
  run systemctl start home-systemcore-logs.mount
  run chown systemcore:systemcore "$logs_dir"
elif mountpoint -q "$logs_dir"; then
  note "$logs_dir is already mounted"
  chown systemcore:systemcore "$logs_dir"
elif [[ ! -e /dev/disk/by-label/$label ]]; then
  warn "no drive labelled $label; logs stay on the eMMC. Format one with --format-nvme."
elif [[ -d $logs_dir && -n "$(ls -A "$logs_dir")" ]]; then
  warn "$logs_dir already holds files, and mounting over it would hide them. Move them,"
  warn "then run: sudo systemctl start home-systemcore-logs.mount && sudo chown systemcore:systemcore $logs_dir"
else
  systemctl start home-systemcore-logs.mount
  chown systemcore:systemcore "$logs_dir"
  note "mounted $logs_dir"
fi

# --- 5.3 Name the CAN interface can_s0 -----------------------------------------------------
log "5.3 can_s0 udev rule"
rules=etc/udev/rules.d/70-can-interface-names.rules
rules_dst=$root/$rules
active_lines() { grep -Ev '^[[:space:]]*(#|$)' "$1" || true; }
if [[ -f $rules_dst ]] && [[ "$(active_lines "$rules_dst")" == "$(active_lines "$here/$rules")" ]]; then
  note "unchanged: /$rules"
elif [[ -f $rules_dst ]]; then
  backup "$rules_dst"
  # Comment out every active line, then add ours as the only active one.
  sed -i -E '/^[[:space:]]*(#|$)/! s/^/#/' "$rules_dst"
  cat "$here/$rules" >> "$rules_dst"
  note "commented out the existing rules and added can_s0 to /$rules"
  run udevadm control --reload
else
  install_file "$rules" || true
  run udevadm control --reload
fi

# --- 5.4 Override the CAN bus service ------------------------------------------------------
log "5.4 limelight_canbusprocess.service override"
install_unit_file etc/systemd/system/limelight_canbusprocess.service.d/override.conf
daemon_reload

# --- 7.1.1 Static eth0 address, no gateway -------------------------------------------------
log "7.1 Wired peripheral network on eth0"
dhcpcd=$root/etc/dhcpcd.conf
fragment=$here/fragments/dhcpcd.conf.eth0
# Prints the eth0 block(s) of dhcpcd.conf. A block runs from "interface eth0" to the next
# interface/ssid/profile line. $(...) drops its trailing blank lines before comparing.
eth0_block() {
  awk '
    /^[[:space:]]*(interface|ssid|profile)[[:space:]]/ { in_eth0 = ($1 == "interface" && $2 == "eth0" && NF == 2) }
    in_eth0 { print }
  ' "$1"
}
if [[ -f $dhcpcd ]] && [[ "$(eth0_block "$dhcpcd")" == "$(cat "$fragment")" ]]; then
  note "unchanged: eth0 block in /etc/dhcpcd.conf"
else
  backup "$dhcpcd"
  tmp=$(mktemp)
  if [[ -f $dhcpcd ]] && grep -Eq '^[[:space:]]*interface[[:space:]]+eth0[[:space:]]*$' "$dhcpcd"; then
    # Replace the first eth0 block with the fragment and drop any others.
    awk -v frag="$fragment" '
      /^[[:space:]]*(interface|ssid|profile)[[:space:]]/ {
        in_eth0 = ($1 == "interface" && $2 == "eth0" && NF == 2)
        if (in_eth0 && !done) {
          while ((getline line < frag) > 0) print line
          print ""
          done = 1
        }
      }
      !in_eth0 { print }
    ' "$dhcpcd" > "$tmp"
    note "replaced the eth0 block in /etc/dhcpcd.conf"
  else
    { [[ -f $dhcpcd ]] && cat "$dhcpcd" && echo; cat "$fragment"; } > "$tmp"
    note "added an eth0 block to /etc/dhcpcd.conf"
  fi
  if [[ -f $dhcpcd ]]; then cat "$tmp" > "$dhcpcd"; else install -D -m 644 "$tmp" "$dhcpcd"; fi
  rm -f "$tmp"
  note "the new eth0 address takes effect after a reboot"
fi

# --- 7.1.2 DHCP server, 7.1.3 routing ------------------------------------------------------
install_file etc/dnsmasqeth.conf || true
install_unit_file etc/systemd/system/temucore_dnsmasqeth.service
install_unit_file etc/systemd/system/temucore-forward.service

# --- 7.1.4 mDNS across subnets -------------------------------------------------------------
avahi=$root/etc/avahi/avahi-daemon.conf
avahi_changed=0
reflector_on() {
  awk '
    /^[[:space:]]*\[/ { in_r = ($0 ~ /^[[:space:]]*\[reflector\][[:space:]]*$/) }
    in_r && /^[[:space:]]*enable-reflector[[:space:]]*=[[:space:]]*yes[[:space:]]*$/ { found = 1 }
    END { exit !found }
  ' "$1"
}
if [[ ! -f $avahi ]]; then
  warn "/etc/avahi/avahi-daemon.conf not found; skipping the mDNS reflector"
elif reflector_on "$avahi"; then
  note "unchanged: avahi reflector already enabled"
else
  backup "$avahi"
  tmp=$(mktemp)
  # Under [reflector], replace any (possibly commented-out) enable-reflector line, or add one
  # after the section header. Add the section if it's missing.
  awk '
    /^[[:space:]]*\[/ {
      if (in_r && !set) { print "enable-reflector=yes"; set = 1 }
      in_r = ($0 ~ /^[[:space:]]*\[reflector\][[:space:]]*$/)
      if (in_r) seen = 1
      print
      next
    }
    in_r && /^[[:space:]]*#?[[:space:]]*enable-reflector[[:space:]]*=/ {
      if (!set) { print "enable-reflector=yes"; set = 1 }
      next
    }
    { print }
    END {
      if (in_r && !set) { print "enable-reflector=yes"; set = 1 }
      if (!seen) { print ""; print "[reflector]"; print "enable-reflector=yes" }
    }
  ' "$avahi" > "$tmp"
  cat "$tmp" > "$avahi"
  rm -f "$tmp"
  avahi_changed=1
  note "enabled the reflector in /etc/avahi/avahi-daemon.conf"
fi

# --- 7.1.5 Enable ----------------------------------------------------------------------------
daemon_reload
run systemctl enable --now temucore_dnsmasqeth.service temucore-forward.service
if ((avahi_changed)); then
  run systemctl restart avahi-daemon
fi

log "Done. Reboot to apply the CAN interface name, the CAN service override and the eth0 address:"
note "sudo reboot"
note "Then check the box with section 6 of the guide (docs/on-device-setup.md)."
note "The boot configuration (section 3) isn't done by this script; do it by hand if you haven't."
