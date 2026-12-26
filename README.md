# isoimager

A tool for ISO images: put them on USB sticks, check them, make them and copy CDs/DVDs to them.
It is one bash script with a menu, runs offline in a terminal (so it also works from a
recovery system), refuses the computer's own disk and asks you to type the stick's name before
anything is erased.

* **Write** an ISO to a USB stick and read it back to check it. Linux ISOs are copied byte for
  byte; Windows ISOs are written properly (FAT32 stick, install file over 4 GB split to fit).
* **Verify** an ISO against a published SHA256, a SHA256SUMS file and/or a GPG signature.
* **Create** an ISO from a folder, bootable when the folder has boot files, or from several files
  and folders at once.
* **Back up** a CD or DVD to an ISO.

| Folder | For |
| --- | --- |
| [linux](linux/) | Linux Mint, Debian, Ubuntu, Raspberry Pi OS: one bash script |
| [tests](tests/) | the test script |

For Raspberry Pi SD card images (`.img`) use sdimager instead.

## Version

The current version is in [VERSION](VERSION); `isoimager --version` prints it. What changed in
each version is in [CHANGELOG.md](CHANGELOG.md).
