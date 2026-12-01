# lunabsd-iso: the LunaBSD live ISO

Part of LunaBSD; the project's rules, layout and facts are in lunabsd-setup's
CLAUDE.md (a checkout next to this one: ../lunabsd-setup/CLAUDE.md). They all
apply here: POSIX sh with tabs, user-facing text for non-experts, never claim
something works unless it ran (say where: fixture, VM, real hardware).

- The image carries the LunaBSD tree (`/usr/local/share/freebsd-setup`):
  lunabsd-setup and the parts its `components.conf` names, put together by
  its `tools/compose.sh`. `build.sh` and `build-in-vm.sh` compose it from the
  lunabsd-setup checkout next to this repository (`LUNABSD_SETUP=DIR`,
  or `LUNABSD_TREE=DIR` for a tree already composed). Runtime code on the
  live system reads the tree there (`FBS_LIB=/usr/local/share/freebsd-setup/lib`:
  `hw.sh`, `live.sh`, `wifi.sh`, `redact.sh`), never this repository.
- The live ISO decides hardware at boot (`live/luna_live`); nothing
  hardware-specific is baked into the image.
- `packages.txt` is hand-picked, not the plasma6-plasma meta package; it must
  keep `plasma6-plasma-integration-qt6` (without it Qt 6.11 crashes KWin).
- Real-hardware starts report themselves: `live/luna-live-report` writes to
  `LUNALOGS/` on the EFI partition of the stick it started from, nowhere else;
  `sh tests/stick-logs.sh` reads them from Linux.

Tests (Linux):

```sh
sh tests/live-wifi-test.sh                          # Intel Wi-Fi driver choice
sh build-in-vm.sh                                   # the ISO, in a FreeBSD VM
sh tests/vm/run-live-test.sh out/lunabsd-*.iso uefi # MEDIA=usb, PLASMA=fallback, DRIVER=i915kms
sh tests/vm/bootmenu-shot.sh out/lunabsd-*.iso 1920x1080  # the boot menu on a framebuffer (UEFI): a picture to look at
sh tests/vm/run-secureboot-test.sh out/lunabsd-*.iso setup|mok
```

If OVMF is under /usr/share/edk2 on your host, pass
`OVMF_CODE=/usr/share/edk2/x64/OVMF_CODE.4m.fd OVMF_VARS=/usr/share/edk2/x64/OVMF_VARS.4m.fd`.
QEMU has no KMS graphics: the live KDE session runs only on real hardware.

`run-live-test.sh` also runs the graphical installer on the image's own
PyQt6 and Qt (`INSTALLER_CHECKS=no` leaves it out): `luna-installer
--screenshots` off screen must load every page without a QML warning, the tree's
`installer/tests/installer-test.py` and `installer/tests/behaviour-test.py` (when it
has them) must pass, and a
slot-result check reports with `info:` whether FreeBSD's PyQt6 package has the
bug that makes value-returning slots give QML `undefined`.
