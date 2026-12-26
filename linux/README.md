# isoimager

A tool for ISO images on Linux (Linux Mint, Debian, Ubuntu, Raspberry Pi OS). It's one bash
script with a menu. It runs offline in a terminal and needs no web server or desktop, so it also
works from a recovery system.

* **write**: put an ISO on a USB stick, then read it back to check it
* **verify**: check an ISO against a published checksum and/or GPG signature
* **create**: make an ISO from a folder (bootable when the folder has boot files), or from
  several files and folders at once
* **backup**: copy a CD or DVD to an ISO, and read the disc again to check it

## Install

```bash
sudo apt install xorriso dosfstools fdisk wimtools gnupg   # what most jobs need
sudo apt install mtools isolinux grub-pc-bin genisoimage    # optional: for making bootable ISOs
sudo apt install gddrescue                                  # optional: for scratched discs
sudo install -m 755 isoimager /usr/local/sbin/isoimager
```

The tool tells you if a program is missing and which package has it.

## The menu

```bash
sudo isoimager
```

1. Choose a job: write an ISO to a USB stick, check an ISO, make an ISO from a folder, copy a CD
   or DVD, compare a USB stick with an ISO, or show what is in an ISO.
2. Choose the ISO, the USB stick or the drive. Only USB sticks and card readers are listed, with
   their size, model and partition names. ISO files in your home folder and the folders in it are
   listed newest first. You can also type a path (Tab completes it, `~/` works).
3. The next screen shows all the settings. Type a setting's number to change it, `s` to start or
   `b` to go back.
4. The job runs with the same checks and questions as the typed commands below. Before a stick is
   erased you have to type its device name. When the job ends you're back in the menu.

Ctrl-C during a job stops that job, cleans up and returns to the menu. In the menu itself it quits.

## Typed commands

```bash
isoimager list                                          # find the stick, e.g. /dev/sdb
sudo isoimager write ubuntu.iso /dev/sdb --check SHA256SUMS
isoimager verify ubuntu.iso SHA256SUMS SHA256SUMS.gpg
isoimager create ~/my-files ~/my-files.iso
isoimager create ~/photos ~/notes.txt ~/backup.iso      # several files and folders
sudo isoimager backup /dev/sr0 ~/old-disc.iso
isoimager info ubuntu.iso
```

### write

```
sudo isoimager write ISO DEVICE [--check SHA256|SUMSFILE] [--no-verify] [--dd] [--tempdir DIR] [--yes] [--force]
```

It refuses to write if:
* the target is a partition (`/dev/sdb1`) rather than the whole stick, or a CD/DVD drive
* the target is a disk this computer is running from
* the ISO file is stored on the target itself
* the target is too small
* the target looks like a SATA/NVMe disk or is over 2 TB (needs `--force`)

With `--check`, the ISO is first checked against the published SHA256 (or a checksum file such as
`SHA256SUMS`), and nothing is erased if it differs. Then it shows the target and **you have to type
its name**. It unmounts the stick's partitions if needed (it asks first) and hides the stick from
the desktop's auto-mounter while it works.

**Linux ISOs** (and any other ISO with a partition table, a "hybrid" ISO) are copied byte for byte.
Then the caches are dropped, the stick is read back and its SHA-256 is compared with the ISO's.
An ISO without a partition table is made for CDs/DVDs only and may not boot from a stick; the tool
says so and asks before writing it.

**Windows ISOs** (10, 11 and Windows PE based discs) are recognised by their files (`sources/`,
`bootmgr`, `efi/microsoft/boot`). A Windows ISO copied byte for byte does not boot from a stick, so:
1. The stick gets an MBR partition table with one FAT32 partition (marked active).
2. All of the ISO's files are copied onto it.
3. FAT32 can't hold files over 4 GB. If `sources/install.wim` is bigger, it is split into
   `install.swm`, `install2.swm`, ... (3800 MiB each) with wimlib, which Windows Setup reads
   directly. An `install.esd` over 4 GB is first converted to a normal WIM in a temporary folder
   (`/var/tmp`, or `--tempdir DIR`; needs about twice its size), because .esd files can't be
   split as they are. This happens before the stick is touched.
4. The stick is unmounted, the caches are dropped and **every file is read back** and compared
   (SHA-256) with the ISO. The split parts are checked with `wimlib-imagex verify`, and must hold
   the same Windows editions as the ISO's install image. `fsck.fat` checks the filesystem.

The stick boots on UEFI computers: every Windows 11 PC and nearly every Windows 10 one. Legacy
BIOS boot is not set up. `--dd` copies a Windows ISO byte for byte anyway.

### verify

```
isoimager verify ISO [CHECKSUM] [SUMSFILE] [SIGNATURE] [KEYFILE] [DEVICE]
                     [--sig FILE] [--key FILE] [--fingerprint FPR] [--files]
```

Give any of these, in any order; what each file is, is recognised from its contents:

* the **checksum** from the download page: SHA256 (or SHA512, SHA384, SHA224, SHA1, MD5; the last
  two only show a damaged download, so you get a warning)
* a **checksum file**: `SHA256SUMS`, `sha256sum.txt`, `x.iso.sha256`, Fedora's `CHECKSUM`
  (GNU `hash  name` and BSD `SHA256 (name) = hash` lines; the line for the ISO's file name is
  used, or the only line if there is one). A clear-signed file has its signature checked too.
* a **GPG signature** (`.gpg`, `.sig`, `.asc`, armored or binary). With a checksum file it is the
  checksum file's signature (Ubuntu, Debian, Mint); without one, the ISO's own (Arch, Tails, ...).
* the **publisher's public key** file. Without one, your own GPG keyring and this computer's
  distribution keys are used. Ubuntu's ISO signing key comes with Ubuntu and Linux Mint, so an
  Ubuntu ISO checks out of the box. Nothing is downloaded.
* a **USB stick**: does it hold this ISO? Byte for byte for Linux ISOs, file by file for Windows
  sticks made by `write` (needs sudo).

A good signature shows the signer's name and full key fingerprint: compare it with the one on the
publisher's website, or pass it with `--fingerprint` to have it checked. A signature made with
a revoked key fails; one made with a key that has expired since gives a warning.

`--files` (needs sudo) also checks the files inside the ISO against the ISO's own `md5sum.txt` or
`sha256sum.txt` (Ubuntu and Debian have one), like the "check disc for defects" boot entry. A
difference in a boot image (`isolinux.bin`, `eltorito.img`) is normal and only reported.

With nothing to compare, it prints the ISO's SHA-256.

### create

```
isoimager create SOURCE... ISO [--label NAME] [--no-boot] [--keep-folder] [--overwrite]
```

Makes an ISO 9660 image with Rock Ridge (Linux names and permissions) and Joliet (Windows names).
Files over 4 GB work (ISO level 3). It does not need root.

The last name is the ISO to make. Every SOURCE before it goes to the ISO's root:

| SOURCE | In the ISO |
| --- | --- |
| `FILE` | the file, under its own name |
| `FOLDER` | the folder, under its own name, with everything in it |
| `FOLDER/.` | only what is inside the folder |

A single `FOLDER` on its own is the exception: the ISO holds what is inside it, so the disc *is*
that folder (as in 1.0). Add `--keep-folder` to put the folder itself at the root instead. So:

```bash
isoimager create ~/music music.iso                      # /album1, /album2, ...
isoimager create ~/music music.iso --keep-folder        # /music/album1, ...
isoimager create ~/music/. ~/cover.jpg music.iso        # /album1, /album2, /cover.jpg
isoimager create ~/music ~/cover.jpg music.iso          # /music/album1, /cover.jpg
```

Two things with the same name at the root are refused, also when they differ only in upper and
lower case (Windows would see them as the same). A file given as a link is stored as the file it
points to, under the link's name.

It is **bootable** when it is made from one folder that has boot files, for example an unpacked
distribution ISO (an ISO made from several sources is a plain data disc):
* BIOS: `isolinux.bin` (isolinux/syslinux), GRUB's `boot/grub/i386-pc/eltorito.img`
* UEFI: an EFI boot image in the folder (`boot/grub/efi.img`, `images/efiboot.img`, ...), or else
  one is made from the folder's `EFI/BOOT/BOOT*.EFI` files (needs mtools)
* Linux ISOs also get boot code for USB sticks (needs `isolinux` or `grub-pc-bin`), so they can be
  written with `write`
* Windows: `boot/etfsboot.com` and `efi/microsoft/boot/efisys.bin`. A Windows folder with a file
  over 4 GB gets a UDF filesystem (made with genisoimage), like Microsoft's own ISOs.

Linux boot menus often find their disc by its label. If the folder's boot menu names one
(`CDLABEL=`, `archisolabel=`), that label is used, otherwise the folder name (the ISO's name when
it is made from several sources). `--label` sets it.

After writing it checks the new ISO: the MD5 of every file is compared with what was read from
the sources, and the file count must match. It writes `ISO.sha256` next to the ISO. If anything
fails, the unfinished ISO is deleted.

### backup

```
sudo isoimager backup DRIVE ISO [--rescue] [--no-verify] [--overwrite]
```

Copies a data CD, DVD or Blu-ray (ISO 9660 or UDF) to an ISO: exactly as much as the disc says it
holds, so the trailing run-out sectors of a burned CD don't cause read errors. Then it reads the
disc a second time and compares, and writes `ISO.sha256`. An audio CD has no data to copy; use a
CD ripper for music. Encrypted video DVDs can't be read this way.

`--rescue` uses ddrescue for scratched discs: it reads everything that can be read, then retries
the bad spots three times. If some parts stay unreadable, the ISO is kept with zeros in those
places and a `.map` file; run the same command again (after cleaning the disc) to retry only the
missing parts.

### info and list

`isoimager info ISO` shows the size, label, date, how it boots (CD/DVD, USB) and, with sudo,
whether it is a Windows or Linux ISO and how `write` would write it (for Windows: the editions in
the install image). `isoimager list` shows the disks and CD/DVD drives, with the system disk
marked.

## Exit codes

0 = success, 3 = stopped with an error message or a check failed, 130/143 = interrupted. Anything
else is an unexpected failure, and the failing command is printed.

## What was tested

Version 1.0.0, in an Ubuntu 26.04 virtual machine (the base of Linux Mint 27; kernel 7.0, xorriso
1.5.6, wimlib 1.14) with an emulated USB stick and an emulated DVD drive, plus the test script in
[`../tests/run_all.sh`](../tests/run_all.sh) with loop devices as sticks. Version 1.1.0 ran the
whole test script again with HOME unset, as it is when ISOImager runs from a systemd service, with
new tests for `create` from several files and folders (layout, `FOLDER/.`, `--keep-folder`, clashing
names, names with spaces, `=` and `\`):

* **write**: the real Ubuntu 26.04.1 server ISO, checked against Ubuntu's `SHA256SUMS` before
  writing and read back. Test Windows ISOs with a 4.2 GB `install.wim` (two editions) and a solid
  4.2 GB `install.esd`: split into two `install.swm` parts, every file read back, the editions
  matched. A changed file on the stick, a wrong checksum (nothing erased), a too-small stick, a
  partition as target, a wrong typed name, Ctrl-C during a write.
* **verify**: the real Ubuntu ISO with `SHA256SUMS` and `SHA256SUMS.gpg`, checked with the key
  that comes with Ubuntu. Test signatures of every kind (armored, binary, clear-signed, of the ISO
  itself), a changed checksum file, a changed ISO, an unknown key, `--fingerprint`.
* **create**: the Ubuntu 26.04.1 ISO (GRUB) and GParted Live 1.8.1 (isolinux) were unpacked and
  rebuilt from the folder. Both rebuilt ISOs booted to the live system in QEMU in all four ways:
  BIOS from a DVD, BIOS from a USB stick, UEFI from a DVD, UEFI from a USB stick.
* **backup**: GParted Live (ISO 9660) and a test Windows ISO (UDF, 4.25 GB) in the virtual DVD
  drive; both copies were byte-for-byte identical to the original files, with and without
  `--rescue`. An empty drive gives a clear message.

Not tested: a real Windows ISO and real Windows Setup booting from the stick (only test ISOs
with the same layout), real USB sticks and optical drives (emulated ones were used), audio CDs and
damaged discs.
