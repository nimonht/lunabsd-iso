#!/bin/sh
#
# tests/vm/bootmenu-shot.sh - a picture of the boot menu on a framebuffer.
# Boots the ISO with OVMF (UEFI) in QEMU on a screen of the given size, stops
# the autoboot countdown with the space key (through QEMU's monitor), and
# saves what the screen shows as a PNG. A UEFI computer runs FreeBSD's loader
# on the firmware's framebuffer (efi_max_resolution="1x1" keeps the
# firmware's mode), and the menu then uses the pictures lunabsd-brand.png and
# lunabsd-logo.png, not the ASCII rows in boot/lua: the name must be whole in
# this picture. The check below fails when the loader drew text instead.
#
#   sh tests/vm/bootmenu-shot.sh out/lunabsd-0.1-amd64.iso [WIDTHxHEIGHT]
#
# The size defaults to 1920x1080. It is QEMU's standard VGA with an EDID
# (edid=on,xres=,yres=), which OVMF takes as its screen mode. That VGA only
# knows widths in steps of 8 pixels, so this script runs 1366x768 as 1360x768
# (a real 1366x768 panel differs from it by six columns of pixels).
# Result: tests/vm/live-work-bootmenu-WIDTHxHEIGHT/menu.png; exit status 0
# when the picture was taken at that size and the loader drew the pictures.
#
# The guest has no serial port on purpose: with one in the firmware's console
# (OVMF's usual setup) FreeBSD's loader keeps to its text console and never
# draws a picture (stand/efi/libefi/efi_console.c), which real computers' firmware does not do.
#
# OVMF_CODE=... OVMF_VARS=... name the firmware (for example
# /usr/share/edk2/x64/OVMF_CODE.4m.fd and OVMF_VARS.4m.fd). MENU_WAIT=SECONDS
# is how long space is pressed before the picture (default 25). Needs
# qemu-system-x86_64, OVMF, python3 with Pillow; uses KVM when there is any.
set -eu
ISO=$(realpath "${1:?usage: bootmenu-shot.sh ISO [WIDTHxHEIGHT]}")
RES=${2:-1920x1080}
case "$RES" in
*[!0-9x]*|*x*x*|x*|*x|"") echo "bootmenu-shot.sh: the size is WIDTHxHEIGHT, like 1920x1080" >&2; exit 1 ;;
*x*) ;;
*) echo "bootmenu-shot.sh: the size is WIDTHxHEIGHT, like 1920x1080" >&2; exit 1 ;;
esac
XRES=${RES%x*} YRES=${RES#*x}
if [ $((XRES % 8)) -ne 0 ]; then
	XRES=$((XRES / 8 * 8))
	echo "note: QEMU's VGA has widths in steps of 8 pixels: running as ${XRES}x$YRES"
fi
HERE=$(cd "$(dirname "$0")" && pwd)
W="${WORK:-$HERE/live-work-bootmenu-$RES}"
OVMF_CODE=${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}
OVMF_VARS=${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}
# (the script changes to its work directory before QEMU starts)
for _f in "$OVMF_CODE" "$OVMF_VARS"; do [ -f "$_f" ] || { echo "FAIL: no firmware file $_f (set OVMF_CODE and OVMF_VARS)"; exit 1; }; done
OVMF_CODE=$(realpath "$OVMF_CODE")
ACCEL=tcg,thread=multi CPU=Westmere
[ -w /dev/kvm ] && ACCEL=kvm CPU=max

rm -rf "$W"; mkdir -p "$W"
W=$(cd "$W" && pwd)
cp "$OVMF_VARS" "$W/vars.fd"
# QEMU's monitor socket gets a short name, from inside the work directory: a
# unix socket path of about 100 characters or more does not work.
cd "$W"
QEMU_PID=
stop_qemu() { [ -z "$QEMU_PID" ] || kill "$QEMU_PID" 2> /dev/null || true; }
# (a trap on INT or TERM that does not exit would let the script carry on after it)
trap stop_qemu EXIT
trap 'stop_qemu; exit 130' INT
trap 'stop_qemu; exit 143' TERM

# Not -daemonize (it changes to /), and -nodefaults leaves out the serial port.
qemu-system-x86_64 -machine q35 -accel "$ACCEL" -cpu "$CPU" -smp 2 -m 2G -nodefaults \
	-drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" -drive if=pflash,format=raw,file=vars.fd \
	-drive file="$ISO",media=cdrom,readonly=on -boot d \
	-device VGA,edid=on,xres="$XRES",yres="$YRES" \
	-display none -monitor unix:mon.sock,server=on,wait=off -pidfile qemu.pid &
QEMU_PID=$!

# Space stops the countdown (autoboot_delay is 5 s) and means nothing else to
# the menu; it is pressed every second until the menu has surely been shown.
python3 - mon.sock "$W/menu.png" "${MENU_WAIT:-25}" <<'PY'
import socket, sys, time
path, out, wait = sys.argv[1], sys.argv[2], float(sys.argv[3])
s = socket.socket(socket.AF_UNIX)
for _ in range(100):
    try:
        s.connect(path)
        break
    except OSError:
        time.sleep(0.2)
else:
    print("FAIL: QEMU did not start (no monitor after 20 s)")
    sys.exit(1)
time.sleep(0.5)
s.recv(65536)
start = time.time()
s.settimeout(0.1)
while time.time() - start < wait:
    s.sendall(b"sendkey spc\n")
    time.sleep(1)
    try:
        s.recv(65536)
    except OSError:
        pass
s.settimeout(None)
s.sendall(("screendump %s -f png\n" % out).encode())
time.sleep(2)
s.sendall(b"quit\n")
time.sleep(1)
PY
QEMU_PID=
[ -s menu.png ] || { echo "FAIL: QEMU saved no picture"; exit 1; }
python3 - menu.png "$XRES" "$YRES" "$W" "$RES" <<'PY'
import sys
from PIL import Image
path, w, h, work, asked = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]
im = Image.open(path).convert("RGB")
# the pictures are drawn in parchment tones (#DCD8C0 paper, #BAB5A1 weak, the
# anti-aliased edges in between); the text console only knows grey and white.
# Each picture is counted where the menu puts it: the brand (the name) in the
# band above the menu's frame, the logo right of the frame. Both must be there.
def tones(box):
    part = im.crop(box)
    return sum(n for n, (r, g, b) in part.getcolors(part.width * part.height)
               if abs(r - g) in range(3, 40) and abs(g - b) in range(8, 40) and r > 100)
W, H = im.size
brand = tones((0, 0, int(W * 0.6), int(H * 0.22)))
logo = tones((int(W * 0.33), int(H * 0.25), int(W * 0.75), int(H * 0.9)))
print("screen: %dx%d (asked for %s, QEMU runs %dx%d), pixels in the pictures' colours: %d (name), %d (logo), %s/menu.png"
      % (W, H, asked, w, h, brand, logo, work))
if im.size != (w, h):
    print("FAIL: OVMF did not take the size %dx%d" % (w, h))
    sys.exit(1)
if brand < 300 and logo < 300:
    print("FAIL: the loader drew text, not the pictures (see menu.png)")
    sys.exit(1)
if brand < 300:
    print("FAIL: the name (lunabsd-brand.png) was not drawn, only the logo (see menu.png)")
    sys.exit(1)
if logo < 300:
    print("FAIL: the logo (lunabsd-logo.png) was not drawn, only the name (see menu.png)")
    sys.exit(1)
print("ok:   the boot menu pictures were drawn on a %dx%d screen" % (im.width, im.height))
PY
