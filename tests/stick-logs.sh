#!/bin/sh
#
# tests/stick-logs.sh - read the reports a LunaBSD live USB stick saved about
# its starts (folder LUNALOGS on the stick's EFI partition, written by
# live/luna-live-report): copies them to tests/stick-logs/ and shows the
# newest. Linux (lsblk, mount); run as root, or it asks sudo for the mount.
#
#   sh tests/stick-logs.sh [DISK]      DISK: /dev/sdX (found by its label
#                                      otherwise: $ISO_LABEL in distro.conf)
#
# Nothing on the stick is changed: the partition is mounted read-only.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
# distro.conf of lunabsd-setup (a checkout next to this repository)
. "${LUNABSD_SETUP:-$(dirname "$(dirname "$HERE")")/lunabsd-setup}/distro.conf"
OUT=$HERE/stick-logs
die() { printf 'stick-logs.sh: %s\n' "$*" >&2; exit 1; }
SUDO=""; [ "$(id -u)" -eq 0 ] || SUDO=sudo

disk=${1:-}
if [ -z "$disk" ]; then
	disk=$(lsblk -dlpno NAME,LABEL | awk -v l="$ISO_LABEL" '$2 == l { print $1; exit }')
	[ -n "$disk" ] || die "no disk labelled $ISO_LABEL (plug the stick in, or name it: stick-logs.sh /dev/sdX)"
fi
part=$(lsblk -lpno NAME,FSTYPE "$disk" | awk '$2 == "vfat" { print $1; exit }')
[ -n "$part" ] || die "$disk has no EFI (FAT) partition"

# Already mounted (a desktop may do that): read it there.
mnt=$(findmnt -rno TARGET "$part" 2>/dev/null | head -n 1 || true)
tmp=""
if [ -z "$mnt" ]; then
	tmp=$(mktemp -d)
	trap '$SUDO umount "$tmp" 2>/dev/null || true; rmdir "$tmp" 2>/dev/null || true' EXIT
	$SUDO mount -o ro "$part" "$tmp" || die "could not mount $part"
	mnt=$tmp
fi
[ -d "$mnt/LUNALOGS" ] || { echo "$part: no reports yet (no LUNALOGS folder)"; exit 0; }
mkdir -p "$OUT"
cp "$mnt"/LUNALOGS/*.txt "$OUT/" 2>/dev/null || { echo "$part: no reports yet"; exit 0; }
# Owned by whoever ran sudo, not root.
[ -z "${SUDO_USER:-}" ] || chown -R "$SUDO_USER" "$OUT"
echo "Reports from $part, copied to $OUT:"
ls -l "$mnt/LUNALOGS"
newest=$(find "$OUT" -name "$DISTRO_ID-*.txt" | sort | tail -n 1)
[ -n "$newest" ] || exit 0
printf '\n===== newest: %s\n' "${newest##*/}"
cat "$newest"
