#!/bin/sh
#
# tests/vm/run-live-test.sh - boot the LunaBSD live ISO in QEMU and check
# that the live system starts: boot menu -> ramdisk -> system copied into
# memory -> reroot -> live session. A plain QEMU guest has no KMS graphics,
# so the expected session is the installer alone on a basic framebuffer
# (scfb on UEFI, vesa on BIOS); the test saves a picture of the screen.
# It also loads every graphics driver in the image (that they link against
# the kernel needs no graphics card), and with MEDIA=usb checks that the
# live system saved a report of its start on the stick (LUNALOGS).
#
#   sh tests/vm/run-live-test.sh out/lunabsd-0.1-amd64.iso [uefi|bios]
#
# MEDIA=usb attaches the ISO as a USB stick (the hybrid GPT and its EFI
# partition, as when written with a USB image writer or dd) instead of a DVD.
#
# DRIVER=i915kms (UEFI) makes the live system try that graphics driver
# (luna.test_driver): it loads and finds no card, as a driver that does not
# attach on a real machine; the installer must say so.
#
# PLASMA=fallback (UEFI) makes the live system go the KDE Plasma way although
# QEMU has no graphics driver (luna.test_plasma): the live user is logged in
# on the first console, Plasma is tried and fails, and the installer must
# take over by itself (live/luna-plasma, luna_live fallback).
#
# The installer is also checked on the real FreeBSD packages (neither PLASMA
# nor DRIVER set; INSTALLER_CHECKS=no leaves it out, =yes forces it): as the
# live user, off screen, a PyQt6 slot-result check (reported with "info:", it
# documents a bug of FreeBSD's PyQt6 package and never fails), then
# "luna-installer --screenshots" (every page must load without a QML warning)
# and, when the image has them, installer/tests/installer-test.py and
# installer/tests/behaviour-test.py. The
# tree's tests reach the image: build.sh copies the whole composed tree.
#
# Needs qemu-system-x86_64, OVMF (for uefi), python3. Works without KVM
# (slow: several minutes; the installer checks then take most of an hour:
# INSTALLER_CHECKS=no leaves them out). Result: tests/vm/live-work/serial.log and
# screen.png; exit status 0 when every check passed.
set -eu
ISO=$(realpath "${1:?usage: run-live-test.sh ISO [uefi|bios]}")
FW=${2:-uefi}
HERE=$(cd "$(dirname "$0")" && pwd)
# drive.py (typing on the serial console) is lunabsd-setup's, a checkout next
# to this repository
DRIVE_PY=${LUNABSD_SETUP:-$(dirname "$(dirname "$(dirname "$HERE")")")/lunabsd-setup}/tests/vm/drive.py
[ -f "$DRIVE_PY" ] || { echo "$0: $DRIVE_PY is missing (clone lunabsd-setup next to this repository, or set LUNABSD_SETUP)" >&2; exit 1; }
W="${WORK:-$HERE/live-work}"
OVMF_CODE=${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}
OVMF_VARS=${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}
ACCEL=tcg,thread=multi CPU=Westmere
[ -w /dev/kvm ] && ACCEL=kvm CPU=max

rm -rf "$W"; mkdir -p "$W"
W=$(cd "$W" && pwd)      # absolute: QEMU runs from / once daemonized
FWARGS=""
if [ "$FW" = uefi ]; then
	cp "$OVMF_VARS" "$W/vars.fd"
	FWARGS="-drive if=pflash,format=raw,readonly=on,file=$OVMF_CODE -drive if=pflash,format=raw,file=$W/vars.fd"
fi

# Checks run as root on the live system's serial console. (What the ramdisk
# and the start scripts print goes to the screen only, so the serial line
# is used from the login prompt on, and the checks look at the result.)
checks="printf 'CHECKS-%s\\n' BEGIN; printf 'session=%s\\n' \"\$(cat /var/run/luna-live/session)\"; \
printf 'reason=%s\\n' \"\$(cat /var/run/luna-live/reason)\"; mount -p | head -3; \
zpool list -H -o name,size,alloc lunalive; . /etc/os-release; echo \"\$PRETTY_NAME\"; \
sleep 150; pgrep -lf 'Xorg|sddm|luna-installer|openbox' | cut -c1-90; \
printf 'after=%s\\n' \"\$(cat /var/run/luna-live/session)\"; printf 'reason2=%s\\n' \"\$(cat /var/run/luna-live/reason)\"; \
grep -E -v 'dbus-daemon|qt.qpa.wayland' /var/run/luna-live/plasma.log 2>/dev/null | sed 's/^/plasma: /' | head -150; grep '^== ' /var/run/luna-live/plasma.log 2>/dev/null | sed 's/^/plasma: /'; grep '^ttyv0' /etc/ttys; \
ls /usr/local/etc/sddm.conf.d /usr/local/etc/X11/xorg.conf.d; \
grep -h '(EE)' /var/log/Xorg.0.log 2>/dev/null | head -5; \
glabel status -s | awk '\$1 ~ /^iso9660\// { print \"media=\" \$3 }'; \
printf 'offered=%s\\n' \"\$(su -m luna -c 'doas /bin/sh /usr/local/share/freebsd-setup/install.sh --probe' | awk -F'\\t' '\$1 == \"disk\" { printf \"%s \", \$2 }')\"; \
sed 's/^/driver: /' /var/run/luna-live/driver.log | head -n 120; \
_m=\$(glabel status -s | awk '\$1 ~ /^iso9660\// { print \$3; exit }'); \
_e=\$(gpart show -p \$_m 2>/dev/null | awk '\$4 == \"efi\" { print \$3; exit }'); \
if [ -n \"\$_e\" ] && mount -t msdosfs -o ro /dev/\$_e /mnt; then ls /mnt/LUNALOGS | sed 's/^/stick-report: /'; \
grep -c '^=====' /mnt/LUNALOGS/*.txt | sed 's/^/stick-sections: /'; umount /mnt; fi; \
for m in i915kms amdgpu /boot/modules/radeonkms.ko nvidia-drm; do kldload -n \$m > /dev/null 2>&1; printf 'kmod %s=%s\\n' \$m \$?; done; \
printf 'CHECKS-%s\\n' DONE"
# The installer's own checks, a script for the live system: typed in after the
# checks above as gzip + base64 in short lines (the serial line is slow and
# long lines are fragile), then run. It prints lines the checks below read.
INSTALLER_CHECKS=${INSTALLER_CHECKS:-}
[ -n "$INSTALLER_CHECKS" ] || { [ -z "${PLASMA:-}${DRIVER:-}" ] && INSTALLER_CHECKS=yes || INSTALLER_CHECKS=no; }
case "$INSTALLER_CHECKS" in yes|no) ;; *) echo "run-live-test: INSTALLER_CHECKS is yes or no (not '$INSTALLER_CHECKS')" >&2; exit 2 ;; esac
: > "$W/lt.b64"
if [ "$INSTALLER_CHECKS" = yes ]; then
	cat > "$W/lt.sh" <<'LT'
T=/tmp/lt
TREE=/usr/local/share/freebsd-setup
PY=/usr/local/bin/python3
QT="env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software HOME=$T"
rm -rf $T; mkdir -p $T; chown luna $T
# Does this PyQt6 give a slot declared with result=str a return type? (6.11.0
# with Qt 6.11.2 or newer registers it as void: QML then gets undefined.)
cat > $T/meta.py <<'PYEOF'
from PyQt6.QtCore import PYQT_VERSION_STR, QObject, pyqtSlot, qVersion
class T(QObject):
    @pyqtSlot(str, result=str)
    def f(self, s):
        return s
m = T().metaObject()
i = m.indexOfMethod("f(QString)")
t = m.method(i).typeName() if i >= 0 else "unknown"
print("slotresult=%s PyQt6 %s Qt %s" % ({"QString": "ok", "void": "void"}.get(t, "unknown"), PYQT_VERSION_STR, qVersion()))
PYEOF
timeout 120 su -m luna -c "$QT $PY $T/meta.py" 2>&1 | tail -n 5
# Every page loads, with no QML warning (the installer exits with an error)
timeout 900 su -m luna -c "$QT /usr/local/bin/luna-installer --screenshots $T/shots" > $T/shots.log 2>&1
rc=$?
echo "shots-exit=$rc"
grep -a -E '\.qml:[0-9]+|qrc:|file://|^luna-installer:|Traceback' $T/shots.log | head -n 40 | sed 's/^/shots: /'
[ "$rc" -eq 0 ] || tail -n 15 $T/shots.log | sed 's/^/shots-tail: /'
# The installer's logic test (no slot gives QML a result, ask() answers), when the tree has one
I=$TREE/installer/tests/installer-test.py
if [ -f $I ]; then
	timeout 600 su -m luna -c "$QT LUNABSD_TREE=$TREE $PY $I" > $T/logic.log 2>&1
	echo "logic-exit=$?"
	tail -n 30 $T/logic.log | sed 's/^/logic: /'
else
	echo "logic-exit=absent"
fi
# The installer's behaviour test, when the tree has one (about 2.5 minutes with KVM)
B=$TREE/installer/tests/behaviour-test.py
if [ -f $B ]; then
	timeout 1800 su -m luna -c "$QT LUNABSD_TREE=$TREE $PY $B" > $T/behaviour.log 2>&1
	rc=$?
	echo "behaviour-exit=$rc"
	tail -n 40 $T/behaviour.log | sed 's/^/behaviour: /'
else
	echo "behaviour-exit=absent"
fi
LT
	gzip -9 < "$W/lt.sh" | base64 | tr -d '\n' | fold -w 150 > "$W/lt.b64"
fi
python3 - "$W/steps.json" "$FW" "$checks" "${PLASMA:-}" "${DRIVER:-}" "$W/lt.b64" <<'PY'
import json, sys
out, fw, checks, plasma, driver, ltb64 = sys.argv[1:7]
steps = []
if fw == "uefi":
    # the boot menu is on the serial line too (OVMF); send the kernel there
    steps += [[r"Escape to loader prompt", "3", 900],
              [r"OK", 'set console="comconsole,efi"\r', 300],
              # The loader sets the serial port up again: a command typed at
              # once can be lost (once, "set luna.test_plasma=1" was, and the
              # fallback test then saw no Plasma). A pause, then a fresh prompt
              # (the OK already read is matched and dropped; Enter gives the next).
              ["", "", 2], [r"OK", "\r", 10]]
    # (Not hw.broken_txfifo=1, FreeBSD's tunable for QEMU's UART: with it
    # every test lost its serial line right after the root prompt.)
    if plasma == "fallback":
        steps += [[r"OK", "set luna.test_plasma=1\r", 60]]
    if driver:
        steps += [[r"OK", "set luna.test_driver=%s\r" % driver, 60]]
    steps += [[r"OK", "boot\r", 60]]
# The Plasma attempt and its fallback come right after the login prompt.
# Booted from a USB stick, a root login typed in that very second lost the
# serial line (no echo, no kernel message, three times; the fallback itself
# worked: installer up, report saved). Not seen booted as a DVD, nor with
# root logged in earlier: the fallback test logs in once they are over.
if plasma == "fallback":
    steps += [[r"login:", "", 5400], ["", "", 90], ["", "\r", 1]]
steps += [[r"login:", "root\r", 5400],
          [r"#\s*$", checks + "\r", 300],
          [r"CHECKS-DONE", "\r", 900]]
chunks = open(ltb64).read().split()
if chunks:
    steps += [[r"#\s*$", "rm -f /tmp/lt.b64\r", 60]]
    steps += [[r"#\s*$", "echo %s >> /tmp/lt.b64\r" % c, 60] for c in chunks]
    steps += [[r"#\s*$", "b64decode -r < /tmp/lt.b64 | gunzip > /tmp/lt.sh; sh /tmp/lt.sh; printf 'LT-%s\\n' DONE\r", 60],
              [r"LT-DONE", "", 3600]]
json.dump(steps, open(out, "w"))
PY

MEDIAARGS="-drive file=$ISO,media=cdrom,readonly=on -boot d"
if [ "${MEDIA:-dvd}" = usb ]; then
	# Writable, as a real stick: UEFI firmware writes the backup GPT that a
	# hybrid ISO lacks, and finds no partitions on a read-only one.
	# Larger than the ISO, as a real stick is: the hybrid GPT then does not
	# end at the end of the disk.
	qemu-img create -q -f qcow2 -b "$ISO" -F raw "$W/stick.qcow2" "${STICK_SIZE:-4G}"
	MEDIAARGS="-device qemu-xhci -drive if=none,id=stick,file=$W/stick.qcow2,format=qcow2 -device usb-storage,drive=stick,bootindex=0"
fi
# An empty disk to install on: the installer must offer it, and not the stick.
qemu-img create -q -f qcow2 "$W/target.qcow2" 40G
# shellcheck disable=SC2086
qemu-system-x86_64 -machine q35 -accel "$ACCEL" -cpu "$CPU" -smp 4 -m "${VM_MEM:-6G}" $FWARGS \
	$MEDIAARGS -drive file="$W/target.qcow2",format=qcow2,if=virtio \
	-netdev user,id=n0 -device virtio-net-pci,netdev=n0 -vga std \
	-display none -serial unix:"$W/ser.sock",server=on,wait=off \
	-monitor unix:"$W/mon.sock",server=on,wait=off -daemonize -pidfile "$W/qemu.pid"
# BIOS boots: the kernel's console is the screen; the serial line only gets a
# login prompt once the live system runs (ttyu0 is "onifconsole" -> not
# there). Then the test can only wait and take a picture.
rc=0
if [ "$FW" = uefi ]; then
	python3 "$DRIVE_PY" "$W/ser.sock" "$W/serial.log" "$W/steps.json" --stop || rc=$?
else
	sleep "${BIOS_WAIT:-900}"
fi
python3 - "$W/mon.sock" "$W/screen.ppm" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.5); s.recv(65536)
s.sendall(("screendump %s\n" % sys.argv[2]).encode()); time.sleep(2); s.sendall(b"quit\n"); time.sleep(1)
PY
python3 -c "
from PIL import Image; import sys
Image.open('$W/screen.ppm').save('$W/screen.png')" 2>/dev/null || cp "$W/screen.ppm" "$W/screen.png"
if [ "$FW" != uefi ]; then
	# no serial login on BIOS boots: there is no log to check, only the picture
	echo "screen: $W/screen.png (BIOS: look at it, nothing is checked)"
	exit 0
fi
log=$(tr -d '\r' < "$W/serial.log" | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g')
# The boot checks count once they printed CHECKS-DONE; a hang after it (the
# installer checks) is reported by those checks below, not as a lost boot.
if ! printf '%s\n' "$log" | grep -a -q '^CHECKS-DONE'; then
	echo "FAIL: the live system did not get to the checks (see $W/serial.log)"; exit 1
fi
fail=0
check() { if printf '%s\n' "$log" | grep -a -q -E "$2"; then echo "ok:   $1"; else echo "FAIL: $1"; fail=1; fi; }
check "rerooted into the system copied into memory" '^lunalive[[:space:]]+/[[:space:]]+zfs'
if [ "${PLASMA:-}" = fallback ]; then
	check "the live user was logged in on the first console, Plasma tried" '^plasma: == .*starting KDE Plasma .* on /dev/ttyv0 as luna'
	check "Plasma ran inside a ConsoleKit2 session" '^plasma: == ConsoleKit2 sessions'
	check "Plasma itself started, and ended or was ended (startplasma-wayland)" '^plasma: (startplasma-wayland: Shutting down|== .*Plasma did not come up)'
	# KWin's own messages: it got past Qt's start (without KDE's platform
	# theme, plasma-integration, Qt 6.11 crashed it there: signal 11 before
	# a single line)
	check "KWin started and looked for a graphics card" '^plasma: kwin_core: '
	check "Plasma's messages are kept" '^plasma: == .*Plasma ended'
	check "Plasma failed (no graphics driver): the installer took over" '^after=installer'
	check "the installer says why" '^reason2=KDE Plasma did not start'
	check "the first console has its normal login back" '^ttyv0[[:space:]]+"/usr/libexec/getty Pc"'
elif [ -n "${DRIVER:-}" ]; then
	check "the driver $DRIVER was tried" "^driver: == .*kldload -n $DRIVER: exit 0"
	check "it found no card (QEMU), and the live system waited for one" '^driver: == no display device after 30 s'
	check "installer session chosen" '^session=installer'
	check "the installer says the driver found no screen" "^reason=the graphics driver \\($DRIVER\\) loaded but found no screen"
else
	check "installer session chosen (no KMS in QEMU)" '^session=installer'
fi
check "os-release names LunaBSD" '^LunaBSD [0-9.]+ \(FreeBSD 15'
check "X server running" '^[0-9]+ .*Xorg'
check "installer running" '^[0-9]+ .*luna-installer'
# The installer must never offer the stick it runs from (install.sh's
# disk_candidates; after the reroot nothing on the stick is mounted).
media=$(printf '%s\n' "$log" | sed -n 's/^media=\([a-z]*[0-9]*\).*/\1/p' | head -1)
offered=$(printf '%s\n' "$log" | sed -n 's/^offered=//p' | tail -1)
check "the empty disk is offered for installing" '^offered=.*vtbd0'
if [ -n "$media" ] && ! printf ' %s ' "$offered" | grep -q " $media "; then
	echo "ok:   the live media ($media) is not offered for installing (offered: ${offered:-none})"
else
	echo "FAIL: the live media (${media:-not found}) is offered for installing: $offered"; fail=1
fi
# What the live system says about its graphics driver (luna_live), and
# whether every graphics driver in the image loads (links against this
# kernel: no graphics card is needed for that).
check "the live system records its graphics driver attempt" '^driver: == (no graphics driver tried|.*kldload)'
for m in i915kms amdgpu /boot/modules/radeonkms.ko nvidia-drm; do
	check "the graphics driver $m loads" "^kmod $m=0"
done
# A USB stick gets a report of the start on its EFI partition (LUNALOGS);
# a DVD cannot be written to and gets none.
if [ "${MEDIA:-dvd}" = usb ]; then
	check "a report of this start was saved on the stick" '^stick-report: lunabsd-[0-9]{8}-[0-9]{6}\.txt'
	check "the installer's reason points to the report" '^reason2?=.*LUNALOGS'
else
	if printf '%s\n' "$log" | grep -a -q '^stick-report: '; then
		echo "FAIL: a report was written although the media is a DVD"; fail=1
	else
		echo "ok:   no report written on a DVD"
	fi
fi
# The installer on FreeBSD's own PyQt6 and Qt (INSTALLER_CHECKS above).
if [ "$INSTALLER_CHECKS" = yes ]; then
	if [ "$rc" -ne 0 ]; then
		echo "FAIL: the installer checks did not finish in time (the serial driver gave up: see $W/serial.log)"
		fail=1
	fi
	sr=$(printf '%s\n' "$log" | sed -n 's/^slotresult=//p' | tail -1)
	case "$sr" in
	void*) echo "info: PyQt6 registers slot results as void here ($sr): a bug of FreeBSD's PyQt6 package, which the installer works around" ;;
	ok*) echo "info: PyQt6 slot results work here ($sr)" ;;
	unknown*) echo "info: the PyQt6 slot result check could not find its slot ($sr)" ;;
	*) echo "info: the PyQt6 slot result check printed nothing (see $W/serial.log)" ;;
	esac
	if printf '%s\n' "$log" | grep -a -q '^shots-exit=0'; then
		echo "ok:   luna-installer --screenshots loads every page without a QML warning"
	else
		echo "FAIL: luna-installer --screenshots (off screen) did not end well:"
		printf '%s\n' "$log" | grep -a -E '^(shots-exit=|shots: |shots-tail: )' | head -n 60 | sed 's/^/        /'
		fail=1
	fi
	lt=$(printf '%s\n' "$log" | sed -n 's/^logic-exit=//p' | tail -1)
	case "$lt" in
	0) echo "ok:   the installer's logic test passed" ;;
	absent) echo "info: this image's tree has no installer/tests/installer-test.py" ;;
	*)
		echo "FAIL: the installer's logic test (exit status ${lt:-none}):"
		printf '%s\n' "$log" | grep -a '^logic: ' | tail -n 30 | sed 's/^/        /'
		fail=1 ;;
	esac
	bt=$(printf '%s\n' "$log" | sed -n 's/^behaviour-exit=//p' | tail -1)
	case "$bt" in
	0) echo "ok:   the installer's behaviour test passed" ;;
	absent) echo "info: this image's tree has no installer/tests/behaviour-test.py" ;;
	*)
		echo "FAIL: the installer's behaviour test (exit status ${bt:-none}):"
		printf '%s\n' "$log" | grep -a '^behaviour: ' | tail -n 40 | sed 's/^/        /'
		fail=1 ;;
	esac
fi
echo "screen: $W/screen.png"
exit "$fail"
