# Changelog

The version number is kept in [VERSION](VERSION) and in the `VERSION=` line of the script.

## 1.0.0 - 2026-12-26

First version of the Linux script, with a menu and these commands:

* `write`: puts an ISO on a USB stick, then reads it back to check it. Linux and other hybrid
  ISOs are copied byte for byte. Windows ISOs get an MBR stick with one FAT32 partition holding
  the ISO's files; an `install.wim` over 4 GB is split into `install.swm` parts, and an
  `install.esd` is converted first so it can be split. `--check` checks the ISO against a
  published checksum before anything is erased.
* `verify`: checks an ISO against a published SHA256 (or SHA512, SHA1, MD5), a checksum file
  (GNU and BSD formats, clear-signed files too) and/or a GPG signature, or compares it with a
  USB stick it was written to. `--files` checks the files inside against the ISO's own
  `md5sum.txt`/`sha256sum.txt`.
* `create`: makes an ISO from a folder, bootable on BIOS and UEFI, from a DVD or a USB stick,
  when the folder has isolinux, GRUB, EFI or Windows boot files. Every file is checked in the
  new ISO.
* `backup`: copies a CD or DVD to an ISO and reads the disc a second time to check it.
  `--rescue` uses ddrescue for scratched discs.
* `info` and `list`.

The system disk is always refused, and the stick's name has to be typed before it is erased.
