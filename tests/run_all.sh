#!/usr/bin/env bash
# isoimager test run. Needs root, loop devices with partitions, and the kernel's
# iso9660, udf and vfat filesystems (a normal Ubuntu/Mint/Debian machine or VM), plus:
#   sudo apt install xorriso genisoimage wimtools dosfstools mtools gnupg isolinux \
#                    grub-pc-bin gddrescue python3
# Only loop devices (files in WORKDIR) are written to; no real disk is touched.
# Usage: run_all.sh WORKDIR [--big]   (prints PASS/FAIL lines)
#   It also works with HOME unset (env -u HOME run_all.sh ...), as from a systemd service.
#   --big  also writes Windows ISOs with a 4.2 GB install.wim and install.esd
#          (needs about 30 GB of free space and takes a while)
set -u
W=${1:-}
BIG=0
[[ ${2:-} == --big ]] && BIG=1
[[ -n $W ]] || { echo "usage: $0 WORKDIR [--big]" >&2; exit 1; }
S=$(dirname "$(readlink -f "$0")")/../linux/isoimager
T=$(dirname "$(readlink -f "$0")")
if [[ -n $(ls -A "$W" 2>/dev/null) ]]; then echo "$W is not empty; use a new directory" >&2; exit 1; fi
((EUID == 0)) || { echo "run as root" >&2; exit 1; }
mkdir -p "$W"; cd "$W" || exit 1
PASS=0 FAIL=0
pass() { echo "PASS  $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL  $*"; FAIL=$((FAIL + 1)); }
q() { "$S" "$@" >"$W/last.log" 2>&1; }
ok() { local d=$1 rc; shift; q "$@"; rc=$?; if ((rc == 0)); then pass "$d"; else fail "$d (exit $rc)"; tail -n 15 "$W/last.log"; fi; }
bad() { # description expected-text command...
    local d=$1 txt=$2 rc; shift 2
    q "$@"; rc=$?
    if ((rc == 3)) && grep -qiE -- "$txt" "$W/last.log"; then pass "$d"; else fail "$d (exit $rc)"; tail -n 15 "$W/last.log"; fi
}
has() { if grep -qiE -- "$2" "$W/last.log"; then pass "$1"; else fail "$1"; tail -n 15 "$W/last.log"; fi; }
newloop() { rm -f "$1"; truncate -s "$2" "$1"; losetup -fP --show "$1"; }
clean_state() {
    [[ -z $(findmnt -rn | grep /tmp/isoimager\.) && -z $(ls -d /tmp/isoimager.* /var/tmp/isoimager.* 2>/dev/null) &&
       -z $(ls /run/udev/rules.d/99-isoimager-* 2>/dev/null) && -z $(losetup -a | grep -F "$W/iso/") ]]
}
rm -rf /tmp/isoimager.*
mkdir -p "$W/iso" "$W/out" "$W/gpg"

echo "== building test files"
# a Linux-style tree: isolinux + EFI, a checksum list, a label in the boot menu
L=$W/linux
mkdir -p "$L/isolinux" "$L/EFI/BOOT" "$L/live" "$L/boot/grub"
cp /usr/lib/ISOLINUX/isolinux.bin "$L/isolinux/"
cp /usr/lib/syslinux/modules/bios/ldlinux.c32 "$L/isolinux/" 2>/dev/null
printf 'DEFAULT live\nLABEL live\n  KERNEL /live/vmlinuz\n  APPEND boot=live root=live:CDLABEL=TEST_LIVE_1\n' >"$L/isolinux/isolinux.cfg"
head -c 600000 /dev/urandom >"$L/EFI/BOOT/BOOTX64.EFI"
head -c 30M /dev/urandom >"$L/live/filesystem.squashfs"
head -c 5M /dev/urandom >"$L/live/vmlinuz"
echo 'menuentry live {}' >"$L/boot/grub/grub.cfg"
mkdir -p "$L/odd names/ünïcödé"; echo hi >"$L/odd names/ünïcödé/file with spaces.txt"
(cd "$L" && find . -type f ! -name md5sum.txt -printf '%P\0' | xargs -0 md5sum >md5sum.txt)
# a small Windows-style tree
WT=$W/wintree
mkdir -p "$WT/boot" "$WT/efi/microsoft/boot" "$WT/efi/boot" "$WT/sources/en-us" "$W/wsrc"
head -c 4096 /dev/urandom >"$WT/boot/etfsboot.com"
head -c 400000 /dev/urandom >"$WT/bootmgr"
mkfs.vfat -C "$WT/efi/microsoft/boot/efisys.bin" 1440 >/dev/null
head -c 900000 /dev/urandom >"$WT/efi/boot/bootx64.efi"
head -c 5000 /dev/urandom >"$WT/sources/en-us/setup.exe.mui"
echo hi >"$WT/sources/Ünïcode ñame.txt"
for i in 1 2 3; do head -c 20M /dev/urandom >"$W/wsrc/f$i.dll"; done
wimlib-imagex capture "$W/wsrc" "$WT/sources/install.wim" "Windows Test Pro" >/dev/null 2>&1
wimlib-imagex capture "$W/wsrc" "$WT/sources/boot.wim" "Windows PE" >/dev/null 2>&1

echo "== create"
ok "create: Linux tree -> bootable hybrid ISO" create "$L" "$W/iso/linux.iso"
has "create: label taken from the boot menu (CDLABEL=)" "label 'TEST_LIVE_1' found"
has "create: BIOS (isolinux) and UEFI, USB too" "BIOS \(isolinux\) and UEFI, from a DVD or a USB stick"
[[ $(blkid -p -o value -s LABEL "$W/iso/linux.iso") == TEST_LIVE_1 ]] && pass "create: ISO has that label" || fail "create: label"
(cd "$W/iso" && sha256sum -c --quiet linux.iso.sha256) && pass "create: .sha256 file is right" || fail "create: .sha256"
xorriso -indev "$W/iso/linux.iso" -report_el_torito plain 2>/dev/null | grep -q 'UEFI' && pass "create: UEFI El Torito entry (image made from EFI/BOOT)" || fail "create: UEFI entry"
ok "create: Windows tree" create "$WT" "$W/iso/win.iso" --label WIN_TEST
has "create: Windows boot entries" "BIOS and UEFI from a DVD"
ok "create: plain data disc (--no-boot)" create "$L" "$W/iso/data.iso" --no-boot
bad "create: refuses to replace an ISO" "already exists" create "$L" "$W/iso/data.iso"
ok "create: --overwrite replaces it" create "$L" "$W/iso/data.iso" --no-boot --overwrite
bad "create: refuses an ISO inside the folder" "inside the folder" create "$L" "$L/x.iso"
bad "create: refuses a missing folder" "does not exist" create "$W/nope" "$W/out/x.iso"
bad "create: refuses a 33-character label" "at most 32" create "$L" "$W/out/x.iso" --label 123456789012345678901234567890123
# several files and folders in one ISO
M=$W/ms
mkdir -p "$M/a/sub" "$M/b" "$M/e=q\d" "$M/c"
echo 1 >"$M/a/x.txt"; echo 2 >"$M/a/sub/y"; echo 3 >"$M/b/z"; echo 4 >"$M/f.txt"; echo 5 >"$M/e=q\d/w"; echo 6 >"$M/c/F.TXT"
ln -sf f.txt "$M/link.txt"
isolist() { xorriso -indev "$1" -find / -- 2>/dev/null | grep "^'/" | sort | paste -sd' '; }
ok "create: several files and folders" create "$M/a" "$M/b" "$M/f.txt" "$M/link.txt" "$M/e=q\d" "$W/out/multi.iso"
has "create: several -> not bootable, says why" "not bootable \(only an ISO made from the contents of one folder"
[[ $(isolist "$W/out/multi.iso") == "'/' '/a' '/a/sub' '/a/sub/y' '/a/x.txt' '/b' '/b/z' '/e=q\d' '/e=q\d/w' '/f.txt' '/link.txt'" ]] &&
    pass "create: each one at the root under its own name" || { fail "create: several (layout)"; isolist "$W/out/multi.iso"; }
[[ $(blkid -p -o value -s LABEL "$W/out/multi.iso") == MULTI ]] && pass "create: label from the ISO's name" || fail "create: several (label)"
ok "create: FOLDER/. puts only its contents at the root" create "$M/a/." "$M/f.txt" "$W/out/multi2.iso"
[[ $(isolist "$W/out/multi2.iso") == "'/' '/f.txt' '/sub' '/sub/y' '/x.txt'" ]] &&
    pass "create: contents and a file side by side" || { fail "create: FOLDER/. (layout)"; isolist "$W/out/multi2.iso"; }
ok "create: one folder alone -> its contents (as before)" create "$M/a" "$W/out/one.iso"
[[ $(isolist "$W/out/one.iso") == "'/' '/sub' '/sub/y' '/x.txt'" ]] && pass "create: one folder layout" || fail "create: one folder (layout)"
ok "create: one folder with --keep-folder" create "$M/a" "$W/out/keep.iso" --keep-folder
[[ $(isolist "$W/out/keep.iso") == "'/' '/a' '/a/sub' '/a/sub/y' '/a/x.txt'" ]] && pass "create: --keep-folder layout" || fail "create: --keep-folder (layout)"
ok "create: a single file" create "$M/f.txt" "$W/out/file.iso"
echo 7 >"$M/my fïle ü.txt"
ok "create: a name with spaces and accents" create "$M/my fïle ü.txt" "$M/b" "$W/out/names.iso"
[[ $(isolist "$W/out/names.iso") == "'/' '/b' '/b/z' '/my fïle ü.txt'" ]] && pass "create: that name kept" || { fail "create: name (layout)"; isolist "$W/out/names.iso"; }
bad "create: refuses two things with the same name" "would be called 'sub'" create "$M/a/." "$M/a/sub" "$W/out/x.iso"
bad "create: same name in other case refused too" "would be called 'F.TXT'" create "$M/f.txt" "$M/c/F.TXT" "$W/out/x.iso"
bad "create: refuses a device as a source" "not a file or a folder" create "$M/f.txt" /dev/null "$W/out/x.iso"
bad "create: refuses the ISO inside a source folder" "inside the folder" create "$M/f.txt" "$M/b" "$M/b/x.iso"
[[ ! -e $W/out/x.iso ]] && pass "create: nothing made when refused" || fail "create: refused but made"
ok "create: a Linux tree and a file -> data disc" create "$L" "$M/f.txt" "$W/out/mixed.iso"
has "create: mixed is not bootable" "not bootable"
clean_state && pass "create: nothing left behind" || fail "create: leftovers"

echo "== verify"
LI=$W/iso/linux.iso
H=$(sha256sum "$LI" | cut -d' ' -f1)
ok "verify: right SHA256" verify "$LI" "$H"
bad "verify: wrong SHA256" "does NOT match" verify "$LI" "$(printf '%064d' 0)"
printf '%s *linux.iso\n%s  other.iso\n' "$H" "$(sha256sum "$WT/bootmgr" | cut -d' ' -f1)" >"$W/gpg/SHA256SUMS"
ok "verify: SHA256SUMS (GNU format)" verify "$LI" "$W/gpg/SHA256SUMS"
printf 'SHA256 (linux.iso) = %s\nSHA512 (linux.iso) = %s\n' "$H" "$(sha512sum "$LI" | cut -d' ' -f1)" >"$W/gpg/bsd.txt"
ok "verify: BSD format, picks SHA512" verify "$LI" "$W/gpg/bsd.txt"
has "verify: used sha512" "published sha512"
echo "$H" >"$W/gpg/renamed.sha256"
ok "verify: file with only a hash" verify "$LI" "$W/gpg/renamed.sha256"
printf '%s  something-else.iso\n%s  another.iso\n' "$H" "$H" >"$W/gpg/wrong.txt"
bad "verify: no entry for this ISO" "has no checksum for 'linux.iso'" verify "$LI" "$W/gpg/wrong.txt"
ok "verify: MD5 works" verify "$LI" "$(md5sum "$LI" | cut -d' ' -f1)"
has "verify: MD5 warning" "weak checksum"
ok "verify: nothing given prints SHA256" verify "$LI"
has "verify: SHA256 shown" "$H"
ok "verify --files: the ISO's own md5sum.txt" verify "$LI" --files
has "verify --files: counted" "every file listed in md5sum.txt"

# GPG: a test key, signatures of every kind
export GNUPGHOME=$W/gpg/home
mkdir -p -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-gen-key "ISO Test Signer <test@example.invalid>" ed25519 sign never 2>/dev/null
gpg --batch --quiet --passphrase '' --quick-gen-key "Someone Else <else@example.invalid>" ed25519 sign never 2>/dev/null
FPR=$(gpg --with-colons --list-keys test@example.invalid | awk -F: '$1=="fpr"{print $10; exit}')
FPR2=$(gpg --with-colons --list-keys else@example.invalid | awk -F: '$1=="fpr"{print $10; exit}')
gpg --armor --export test@example.invalid >"$W/gpg/key.asc"
gpg --export test@example.invalid >"$W/gpg/key.gpg"
gpg --armor --export else@example.invalid >"$W/gpg/else.asc"
gpg --batch --yes -u test@example.invalid --armor --detach-sign -o "$W/gpg/SHA256SUMS.gpg" "$W/gpg/SHA256SUMS"
gpg --batch --yes -u test@example.invalid --detach-sign -o "$W/gpg/SHA256SUMS.sig" "$W/gpg/SHA256SUMS"
gpg --batch --yes -u test@example.invalid --clearsign -o "$W/gpg/CHECKSUM" "$W/gpg/SHA256SUMS"
gpg --batch --yes -u test@example.invalid --detach-sign -o "$W/gpg/linux.iso.sig" "$LI"
unset GNUPGHOME
ok "verify: SHA256SUMS + armored signature + key (all by position)" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc"
has "verify: names the signer" "good signature from \"ISO Test Signer"
ok "verify: binary signature and binary key, with options" verify "$LI" "$W/gpg/SHA256SUMS" --sig "$W/gpg/SHA256SUMS.sig" --key "$W/gpg/key.gpg"
ok "verify: clear-signed checksum file" verify "$LI" "$W/gpg/CHECKSUM" "$W/gpg/key.asc"
has "verify: clear-signed signature checked" "Checking the signature inside"
ok "verify: signature of the ISO itself" verify "$LI" "$W/gpg/linux.iso.sig" "$W/gpg/key.asc"
ok "verify: --fingerprint matches" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc" --fingerprint "$FPR"
bad "verify: --fingerprint of another key" "NOT made with the key" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc" "$W/gpg/else.asc" --fingerprint "$FPR2"
bad "verify: key not known" "not in the keys used" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/else.asc"
# HOME is not set when run from a systemd service
if env -u HOME "$S" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" >"$W/last.log" 2>&1; then rc=0; else rc=$?; fi
((rc == 3)) && grep -q "not in the keys used" "$W/last.log" && ! grep -q "unbound variable" "$W/last.log" &&
    pass "verify: signature without HOME set (own and distribution keys)" || { fail "verify: without HOME (exit $rc)"; tail -n 5 "$W/last.log"; }
env -u HOME "$S" verify "$LI" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc" >"$W/last.log" 2>&1 &&
    pass "verify: signature and key without HOME set" || { fail "verify: key without HOME"; tail -n 5 "$W/last.log"; }
mkdir -p "$W/gpg/tampered"
sed '1s/^./0/' "$W/gpg/SHA256SUMS" >"$W/gpg/tampered/SHA256SUMS"
cmp -s "$W/gpg/SHA256SUMS" "$W/gpg/tampered/SHA256SUMS" && sed -i '1s/^./1/' "$W/gpg/tampered/SHA256SUMS"
bad "verify: changed checksum file -> BAD signature" "BAD signature" verify "$LI" "$W/gpg/tampered/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc"
sed 's/^\([0-9a-f]\)\([0-9a-f]\{63\} \)/x\2/; s/^x/0/' "$W/gpg/CHECKSUM" >"$W/gpg/tampered/CHECKSUM"
cmp -s "$W/gpg/CHECKSUM" "$W/gpg/tampered/CHECKSUM" && sed -i 's/^0\([0-9a-f]\{63\} \)/1\1/' "$W/gpg/tampered/CHECKSUM"
bad "verify: changed clear-signed file -> BAD signature" "BAD signature" verify "$LI" "$W/gpg/tampered/CHECKSUM" "$W/gpg/key.asc"
cp "$LI" "$W/out/linux.iso"; printf 'x' | dd of="$W/out/linux.iso" bs=1 seek=4000000 conv=notrunc status=none
bad "verify: changed ISO fails the signed checksum" "does NOT match" verify "$W/out/linux.iso" "$W/gpg/SHA256SUMS" "$W/gpg/SHA256SUMS.gpg" "$W/gpg/key.asc"
bad "verify: changed ISO fails its own signature" "BAD signature" verify "$W/out/linux.iso" "$W/gpg/linux.iso.sig" "$W/gpg/key.asc"
rm -f "$W/out/linux.iso"
head -c 3M /dev/urandom >"$W/out/random.iso"
bad "verify: refuses a file that is not an ISO" "does not look like an ISO" verify "$W/out/random.iso"
gzip -c "$LI" >"$W/out/linux.iso.gz"
bad "verify: compressed ISO -> unpack first" "gzip-compressed" verify "$W/out/linux.iso.gz"
rm -f "$W/out/random.iso" "$W/out/linux.iso.gz"
clean_state && pass "verify: nothing left behind" || fail "verify: leftovers"

echo "== write"
U=$(newloop "$W/out/stick.img" 1G)
ok "write: Linux ISO byte for byte (--check SHA256SUMS)" write "$LI" "$U" --yes --check "$W/gpg/SHA256SUMS"
has "write: read back" "read-back matches the ISO"
[[ $(head -c "$(stat -c %s "$LI")" "$U" | sha256sum | cut -d' ' -f1) == "$H" ]] && pass "write: stick holds the ISO (independent check)" || fail "write: stick content"
ok "verify: ISO against the stick" verify "$LI" "$U"
head -c 1M /dev/urandom | dd of="$U" bs=1M seek=5 conv=notrunc status=none
bad "verify: changed stick is noticed" "does NOT hold this ISO" verify "$LI" "$U"
dd if=/dev/zero of="$U" bs=1M count=2 conv=notrunc status=none
before=$(head -c 4M "$U" | sha256sum)
bad "write: wrong --check stops before erasing" "does NOT match the published" write "$W/iso/data.iso" "$U" --yes --check "$H"
[[ $(head -c 4M "$U" | sha256sum) == "$before" ]] && pass "write: stick untouched after a wrong checksum" || fail "write: stick changed"
ok "write: data ISO without a partition table (warns)" write "$W/iso/data.iso" "$U" --yes
has "write: warned about no partition table" "no partition table"
SMALL=$(newloop "$W/out/small.img" 20M)
bad "write: stick too small" "too small" write "$LI" "$SMALL" --yes
losetup -d "$SMALL"
ok "write: partition table for the next test" write "$LI" "$U" --yes --no-verify
bad "write: refuses a partition" "is a partition" write "$LI" "${U}p1" --yes
"$T/drive_menu.py" "$W/confirm.log" 60 "$S" write "$LI" "$U" -- "Type the device name" "wrong" >/dev/null 2>&1
rc=$?
((rc == 3)) && grep -q "nothing was written" "$W/confirm.log" && pass "write: wrong typed name -> nothing written" || fail "write: typed confirmation (exit $rc)"
"$T/drive_menu.py" "$W/confirm2.log" 120 "$S" write "$LI" "$U" -- "Type the device name" "${U##*/}" >/dev/null 2>&1 &&
    pass "write: right typed name -> written" || fail "write: typed confirmation"
ok "write: Windows ISO -> FAT32 stick" write "$W/iso/win.iso" "$U" --yes
has "write: every file compared" "files are identical to the ISO"
[[ $(blkid -p -o value -s TYPE "${U}p1") == vfat && $(sfdisk -d "$U" | grep -c 'type=c, bootable') == 1 ]] &&
    pass "write: MBR, one bootable FAT32 partition" || fail "write: partition layout"
ok "verify: Windows ISO against the FAT32 stick" verify "$W/iso/win.iso" "$U"
mkdir -p "$W/m"; mount "${U}p1" "$W/m"; echo changed >>"$W/m/bootmgr"; umount "$W/m"
bad "verify: changed file on the FAT32 stick is noticed" "does NOT hold the same files" verify "$W/iso/win.iso" "$U"
ok "write: --dd copies a Windows ISO byte for byte (warns)" write "$W/iso/win.iso" "$U" --yes --dd
has "write: --dd warning" "does not boot from a USB stick"
clean_state && pass "write: nothing left behind" || fail "write: leftovers"

echo "== Ctrl-C"
head -c 400M /dev/urandom >"$L/live/big.bin"
q create "$L" "$W/iso/big.iso" --no-boot
rm -f "$L/live/big.bin"
# (a background job of a script starts with Ctrl-C ignored; python puts it back)
python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' \
    "$S" write "$W/iso/big.iso" "$U" --yes >"$W/int.log" 2>&1 &
p=$!; sleep 4; kill -INT "$p"; wait "$p"; rc=$?
((rc == 130)) && pass "Ctrl-C during write: exit 130" || fail "Ctrl-C during write (exit $rc)"
sleep 1; clean_state && pass "Ctrl-C during write: nothing left behind" || fail "Ctrl-C: leftovers"
n_int=0
for t in 0.2 0.5 1 1.5 2 3 6; do      # at different stages, also while the ISO is being attached
    python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' \
        "$S" write "$W/iso/win.iso" "$U" --yes >"$W/int.log" 2>&1 &
    p=$!; sleep "$t"; kill -INT "$p" 2>/dev/null; wait "$p"
    sleep 1
    if clean_state; then n_int=$((n_int + 1)); else fail "Ctrl-C after ${t}s: leftovers"; findmnt -rn | grep isoimager; losetup -a | grep -F "$W/iso/"; fi
done
((n_int == 7)) && pass "Ctrl-C at 7 different stages: nothing left behind"
"$S" create "$L" "$W/out/int.iso" >"$W/int2.log" 2>&1 &
p=$!; sleep 1; kill -TERM "$p"; wait "$p"; rc=$?
[[ ! -e $W/out/int.iso && ! -e $W/out/int.iso.part ]] && pass "kill during create: no half ISO left" || fail "kill during create (exit $rc)"

echo "== backup (a read-only loop device stands in for the CD drive)"
D=$(losetup -f -r --show "$W/iso/win.iso")
ok "backup: UDF disc to ISO" backup "$D" "$W/out/disc.iso"
cmp -s "$W/iso/win.iso" "$W/out/disc.iso" && pass "backup: copy is identical" || fail "backup: copy differs"
(cd "$W/out" && sha256sum -c --quiet disc.iso.sha256) && pass "backup: .sha256 file is right" || fail "backup: .sha256"
bad "backup: refuses to replace an ISO" "already exists" backup "$D" "$W/out/disc.iso"
ok "backup --rescue (ddrescue)" backup "$D" "$W/out/disc2.iso" --rescue
cmp -s "$W/iso/win.iso" "$W/out/disc2.iso" && [[ ! -e $W/out/disc2.iso.map ]] && pass "backup --rescue: identical, map removed" || fail "backup --rescue"
losetup -d "$D"
D=$(losetup -f -r --show "$LI")
ok "backup: ISO 9660 disc to ISO" backup "$D" "$W/out/disc3"
cmp -s "$LI" "$W/out/disc3.iso" && pass "backup: .iso added, copy identical" || fail "backup: iso9660 copy"
losetup -d "$D"
truncate -s 10M "$W/out/blank.img"
D=$(losetup -f -r --show "$W/out/blank.img")
bad "backup: refuses something that is not a data disc" "no data filesystem" backup "$D" "$W/out/x.iso"
losetup -d "$D"
clean_state && pass "backup: nothing left behind" || fail "backup: leftovers"

echo "== info and list"
ok "info: Linux ISO" info "$LI"
has "info: hybrid" "USB boot: +yes"
ok "info: Windows ISO" info "$W/iso/win.iso"
has "info: Windows, edition listed" "edition: Windows Test Pro"
ok "list" list
ok "--version" --version
grep -q "^isoimager $(cat "$T/../VERSION")\$" "$W/last.log" && pass "--version matches the VERSION file" || fail "version mismatch"
grep -q "^VERSION=\"$(cat "$T/../VERSION")\"\$" "$S" && pass "VERSION line in the script matches the VERSION file" || fail "VERSION line"

echo "== menu"
"$T/drive_menu.py" "$W/menu1.log" 300 "$S" -- \
    "Your choice:" 1 \
    "type the ISO's path" "$LI" \
    "device name such as" "$U" \
    "Number to change" 4 \
    "Checksum or checksum file" "$H" \
    "Number to change" s \
    "Type the device name" "${U##*/}" \
    "Press Enter to go back" "" \
    "Your choice:" q >/dev/null 2>&1
rc=$?
((rc == 0)) && grep -q "Finished without errors" "$W/menu1.log" && grep -q "matches the published sha256" "$W/menu1.log" &&
    pass "menu: write an ISO with a checksum" || fail "menu: write (exit $rc)"
"$T/drive_menu.py" "$W/menu2.log" 300 "$S" -- \
    "Your choice:" 2 \
    "type the ISO's path" "$LI" \
    "Number to change" 2 \
    "Checksum or checksum file" "$W/gpg/SHA256SUMS" \
    "Number to change" 3 \
    "Signature file" "$W/gpg/SHA256SUMS.gpg" \
    "Number to change" 4 \
    "Public key file" "$W/gpg/key.asc" \
    "Number to change" s \
    "Press Enter to go back" "" \
    "Your choice:" q >/dev/null 2>&1
rc=$?
((rc == 0)) && grep -q "All checks passed" "$W/menu2.log" && pass "menu: check an ISO with a signature" || fail "menu: verify (exit $rc)"
"$T/drive_menu.py" "$W/menu3.log" 300 "$S" -- \
    "Your choice:" 3 \
    "Folder:" "$WT" \
    "ISO file:" $'\x15'"$W/out/menu.iso" \
    "Number to change" 3 \
    "Disc label" "MENU_LABEL" \
    "Number to change" s \
    "Press Enter to go back" "" \
    "Your choice:" 7 \
    "Your choice:" q >/dev/null 2>&1
rc=$?
((rc == 0)) && [[ $(blkid -p -o value -s LABEL "$W/out/menu.iso") == MENU_LABEL ]] && grep -q "Please type one of" "$W/menu3.log" &&
    pass "menu: make an ISO, wrong choice handled" || fail "menu: create (exit $rc)"
D=$(losetup -f -r --show "$LI")
"$T/drive_menu.py" "$W/menu5.log" 300 "$S" -- \
    "Your choice:" 4 \
    "device name such as /dev/sr0" "$D" \
    "ISO file:" $'\x15'"$W/out/menu-disc.iso" \
    "Number to change" s \
    "Press Enter to go back" "" \
    "Your choice:" q >/dev/null 2>&1
rc=$?
losetup -d "$D"
((rc == 0)) && cmp -s "$LI" "$W/out/menu-disc.iso" && pass "menu: copy a disc to an ISO" || fail "menu: backup (exit $rc)"
"$T/drive_menu.py" "$W/menu4.log" 120 "$S" -- \
    "Your choice:" 1 \
    "type the ISO's path" "$W/iso/big.iso" \
    "device name such as" "$U" \
    "Number to change" s \
    "Write it anyway" y \
    "Type the device name" "${U##*/}" \
    "Writing" "^C" \
    "Press Enter to go back" "" \
    "Number to change" b \
    "Your choice:" q >/dev/null 2>&1
rc=$?
((rc == 0)) && grep -q "Stopped with Ctrl-C" "$W/menu4.log" && pass "menu: Ctrl-C stops the job, not the menu" || fail "menu: Ctrl-C (exit $rc)"
sleep 1; clean_state && pass "menu: nothing left behind" || fail "menu: leftovers"
losetup -d "$U"

if ((BIG)); then
    echo "== big Windows ISOs (install.wim and install.esd over 4 GB)"
    mkdir -p "$W/bsrc"
    for i in $(seq 1 43); do head -c 100M /dev/urandom >"$W/bsrc/f$i.dll"; done
    rm -f "$WT/sources/install.wim"
    wimlib-imagex capture "$W/bsrc" "$WT/sources/install.wim" "Windows Test Pro" --compress=none >/dev/null 2>&1
    wimlib-imagex append "$W/wsrc" "$WT/sources/install.wim" "Windows Test Home" >/dev/null 2>&1
    rm -rf "$W/bsrc"
    ok "create: Windows tree with a 4.2 GB install.wim (UDF)" create "$WT" "$W/iso/bigwin.iso"
    has "create: UDF files compared" "UDF filesystem are identical"
    BU=$(newloop "$W/out/bigstick.img" 8G)
    ok "write: install.wim split into install.swm" write "$W/iso/bigwin.iso" "$BU" --yes
    has "write: split parts checked" "install.swm parts are complete and hold the same 2 edition"
    wimlib-imagex export "$WT/sources/install.wim" all "$WT/sources/install.esd" --solid --solid-compress=XPRESS >/dev/null 2>&1
    rm -f "$WT/sources/install.wim" "$W/iso/bigwin.iso"
    ok "create: Windows tree with a 4.2 GB install.esd" create "$WT" "$W/iso/bigesd.iso"
    ok "write: install.esd converted and split" write "$W/iso/bigesd.iso" "$BU" --yes
    has "write: esd parts checked" "install.swm parts are complete"
    losetup -d "$BU"
    clean_state && pass "big: nothing left behind" || fail "big: leftovers"
fi

echo
echo "$PASS passed, $FAIL failed"
((FAIL == 0))
