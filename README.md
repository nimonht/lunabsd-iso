# lunabsd-iso

The LunaBSD live ISO: one file that starts from a USB stick or a DVD, on UEFI
and BIOS PCs, into a KDE Plasma desktop running from memory, with the
graphical installer. Downloads: the [Releases page](https://github.com/nimonht/lunabsd-iso/releases).
What LunaBSD is: [lunabsd-setup](https://github.com/nimonht/lunabsd-setup).

| Path | What |
|---|---|
| `build.sh` | builds the ISO on FreeBSD 15 |
| `build-in-vm.sh` | the same from Linux (or anything with QEMU), in a FreeBSD virtual machine |
| `packages.txt`, `size.py` | the packages on the image, and its size before building |
| `ramdisk/`, `boot/` | the first start: the ramdisk that copies the system into memory, the boot menu |
| `live/` | the live session: graphics driver and desktop choice (`luna_live`), KDE Plasma's start (`luna-plasma`), the reports saved on the stick (`luna-live-report`) |
| `tests/` | the live session in QEMU (with the graphical installer on the image's own Qt), a picture of the boot menu, Secure Boot with OVMF, the Intel Wi-Fi choice, reading the stick's reports |
| `docs/BUILDING.md` | how all of it works, and how to change and test it |

The image carries the LunaBSD tree, [lunabsd-setup](https://github.com/nimonht/lunabsd-setup)
with its parts (installer, artwork, Caelestia build). Build with lunabsd-setup
cloned next to this repository:

```sh
git clone https://github.com/nimonht/lunabsd-setup
git clone https://github.com/nimonht/lunabsd-iso && cd lunabsd-iso
sh build-in-vm.sh                                   # Linux, QEMU (KVM makes it fast)
sh tests/vm/run-live-test.sh out/lunabsd-*.iso uefi # boot it in QEMU
```

License: BSD 2-Clause, as lunabsd-setup.
