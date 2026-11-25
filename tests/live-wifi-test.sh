#!/bin/sh
# tests/live-wifi-test.sh - the live system's Intel Wi-Fi driver choice
# (luna_live_wifi in iso/live/luna_live): iwlwifi, and iwm only for cards
# iwm drives when iwlwifi makes no Wi-Fi device of them. That code runs at
# start on real hardware only; here pciconf, sysctl, devctl, kldload and
# sleep are stand-ins. Runs anywhere with a POSIX sh.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
STATE=$T

# the functions, out of the rc script (which needs FreeBSD's rc.subr)
eval "$(sed -n '/^LUNA_IWM_IDS=/p;/^luna_live_wifi_up()/,/^}/p;/^luna_live_iwm_card()/,/^}/p;/^luna_live_wifi_wait()/,/^}/p;/^luna_live_wifi()/,/^}/p' "$HERE/../iso/live/luna_live")"

pciconf() { printf '%s\n' "$PCI"; }
sysctl() { cat "$T/wlan" 2>/dev/null; }
devctl() { echo "devctl $*" >> "$T/calls"; }
kldload() { echo "kldload $*" >> "$T/calls"; [ -z "$IWM_WORKS" ] || echo iwm0 > "$T/wlan"; }
sleep() { echo "sleep" >> "$T/sleeps"; }

pass=0 fail=0
# case NAME PCI WLAN IWM_WORKS WANT_CALLS WANT_WLAN MAX_SLEEPS
case_() {
	PCI=$2 IWM_WORKS=$4
	rm -f "$T/wlan" "$T/wifi.log"
	: > "$T/calls"; : > "$T/sleeps"
	[ -z "$3" ] || echo "$3" > "$T/wlan"
	luna_live_wifi
	calls=$(tr '\n' ';' < "$T/calls")
	wlan=$(cat "$T/wlan" 2>/dev/null)
	sleeps=$(wc -l < "$T/sleeps")
	if [ "$calls" = "$5" ] && [ "$wlan" = "$6" ] && [ "$sleeps" -le "$7" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		echo "FAIL $1: calls='$calls' wlan='$wlan' sleeps=$sleeps; want '$5' '$6' <=$7"
	fi
}

IWL='iwlwifi0@pci0:2:0:0:	class=0x028000 rev=0x59 hdr=0x00 vendor=0x8086 device=0x095a subvendor=0x8086 subdevice=0x5010'
NONE='none3@pci0:2:0:0:	class=0x028000 rev=0x59 hdr=0x00 vendor=0x8086 device=0x095a subvendor=0x8086 subdevice=0x5010'
AX210='iwlwifi0@pci0:2:0:0:	class=0x028000 rev=0x1a hdr=0x00 vendor=0x8086 device=0x2725 subvendor=0x8086 subdevice=0x0024'
BE200='none2@pci0:4:0:0:	class=0x028000 rev=0x1a hdr=0x00 vendor=0x8086 device=0x272b subvendor=0x8086 subdevice=0x00f4'
IWN='iwn0@pci0:2:0:0:	class=0x028000 rev=0x35 hdr=0x00 vendor=0x8086 device=0x0085 subvendor=0x8086 subdevice=0x1311'
RTL='rtw880@pci0:2:0:0:	class=0x028000 rev=0x00 hdr=0x00 vendor=0x10ec device=0xc821 subvendor=0x8086 subdevice=0x095a'

case_ "7265 on iwlwifi: nothing else" "$IWL" iwlwifi0 "" "" iwlwifi0 0
case_ "7265, iwlwifi made no device: iwm" "$IWL" "" yes "devctl detach iwlwifi0;kldload -n if_iwm;" iwm0 25
case_ "7265 without a driver: iwm" "$NONE" "" yes "kldload -n if_iwm;" iwm0 25
case_ "AX210 (iwlwifi only) failing: no wait, no iwm" "$AX210" "" "" "" "" 0
case_ "BE200 without a driver: no wait, no iwm" "$BE200" "" "" "" "" 0
case_ "older card on iwn: untouched" "$IWN" iwn0 "" "" iwn0 0
case_ "Realtek (subdevice looks like a 7265): untouched" "$RTL" "" "" "" "" 0

echo "live-wifi-test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
