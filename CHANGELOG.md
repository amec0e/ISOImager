# Changelog

The version number is kept in [VERSION](VERSION) and in the `VERSION=` line of the script.

## 1.1.0 - 2026-12-26

* `create` takes several files and folders at once: `create SOURCE... ISO`. Each file and folder
  goes to the ISO's root under its own name; `FOLDER/.` puts only what is inside a folder there.
  Two things with the same name at the root (also in other upper/lower case) are refused.
* A single folder still gives its contents, as before (and boots when it has boot files).
  `--keep-folder` puts that folder itself at the root instead. An ISO made from several sources
  is a data disc, labelled after the ISO's name unless `--label` is given.
* A missing source for `create` now says "does not exist" instead of "not a folder".

Fixes:

* `verify` with a signature and no `--key` stopped with "HOME: unbound variable" (exit 1) when
  HOME was not set, for example when run from a systemd service. The home folder now comes from
  the user database then, and the person's own GPG keyring is always named explicitly.
* A stick's device name given right after another job on it (for example `write` and then
  `verify`, one straight after the other from a script) could be refused as "not a block device"
  while the system was still re-reading the stick's partitions. ISOImager now waits for that.
* Ctrl-C at the exact moment an ISO was being mounted could leave it mounted (and its loop
  device in use) until a reboot. Every mount is now known to the clean-up before it is made.
* `info` on a computer that can't mount ISO filesystems now shows what it can and says so,
  instead of stopping with an error.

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
