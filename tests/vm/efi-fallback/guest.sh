#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs in the guest as root (tests/vm/test-efi-fallback.sh): the cases of
# the removable boot fallback. Prints "RESULT: all ok" when every check passed.
set -u
ESP=/boot/efi
BOOT=$ESP/EFI/BOOT
OWN=$ESP/EFI/selvara
STATE=/var/lib/selvara/efi-fallback.sha256
failed=0

sum() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
check() {
    if eval "$2"; then
        echo "  ok    $1"
    else
        echo "  FAIL  $1"
        failed=1
    fi
}
show() { find "$BOOT" -maxdepth 1 -ls 2>&1 | sed 's/^/    /'; }
reinstall() { dpkg -i /root/selvara-base_*_all.deb 2>&1 | grep -iE "efi-fallback|boot fallback" | sed 's/^/    dpkg: /'; }
stub() {
    mkdir -p /root/stub/DEBIAN /root/stub/usr/lib/shim
    printf 'Package: selvara-stub\nVersion: 1\nArchitecture: all\nMaintainer: x <x@x>\nDescription: stub\n' > /root/stub/DEBIAN/control
    echo marker > /root/stub/usr/lib/shim/selvara-stub.txt
    dpkg-deb -b /root/stub /root/stub.deb > /dev/null
}

echo "== T0 starting point"
check "the EFI system partition is mounted" "mountpoint -q $ESP"
check "the normal boot folder has shim, GRUB and its configuration" "[ -f $OWN/shimx64.efi ] && [ -f $OWN/grubx64.efi ] && [ -f $OWN/grub.cfg ]"
cp "$OWN/shimx64.efi" /root/shim.orig

echo "== T1 no removable file: it is created from EFI/selvara"
rm -rf "$BOOT" "$STATE"
reinstall
check "BOOTX64.EFI is the shim" "[ \"\$(sum $BOOT/BOOTX64.EFI)\" = \"\$(sum $OWN/shimx64.efi)\" ]"
check "grubx64.efi is GRUB" "[ \"\$(sum $BOOT/grubx64.efi)\" = \"\$(sum $OWN/grubx64.efi)\" ]"
check "grub.cfg is copied" "cmp -s $BOOT/grub.cfg $OWN/grub.cfg"
check "mmx64.efi is copied" "[ -f $BOOT/mmx64.efi ]"
check "the state holds the shim's checksum" "[ \"\$(cat $STATE)\" = \"\$(sum $BOOT/BOOTX64.EFI)\" ]"
show

echo "== T2 a file that is not ours (OpenCore stand-in) stays"
rm -rf "$BOOT" "$STATE"
mkdir "$BOOT"
echo "OpenCore stand-in" > "$BOOT/BOOTX64.EFI"
echo "oc" > "$BOOT/OC.cfg"
reinstall
check "BOOTX64.EFI is untouched" "[ \"\$(cat $BOOT/BOOTX64.EFI)\" = 'OpenCore stand-in' ]"
check "nothing else was added to EFI/BOOT" "[ \"\$(ls $BOOT | tr '\\n' ' ')\" = 'BOOTX64.EFI OC.cfg ' ]"
check "no state was written" "[ ! -e $STATE ]"

echo "== T3 a copy of the shim made by hand, no state: adopted and completed"
rm -rf "$BOOT" "$STATE"
mkdir "$BOOT"
cp "$OWN/shimx64.efi" "$BOOT/BOOTX64.EFI"
reinstall
check "GRUB and its configuration were added" "[ -f $BOOT/grubx64.efi ] && [ -f $BOOT/grub.cfg ]"

echo "== T4 shim update: the dpkg trigger brings the copy along"
stub
printf 'x' >> "$OWN/shimx64.efi"
dpkg -i /root/stub.deb > /dev/null 2>&1
check "BOOTX64.EFI follows the changed shim" "[ \"\$(sum $BOOT/BOOTX64.EFI)\" = \"\$(sum $OWN/shimx64.efi)\" ]"
cp /root/shim.orig "$OWN/shimx64.efi"
dpkg -r selvara-stub > /dev/null 2>&1
check "and follows it back (removal triggers too)" "[ \"\$(sum $BOOT/BOOTX64.EFI)\" = \"\$(sum /root/shim.orig)\" ]"

echo "== T5 OpenCore stand-in and a shim update: still untouched"
rm -rf "$BOOT" "$STATE"
mkdir "$BOOT"
echo "OpenCore stand-in" > "$BOOT/BOOTX64.EFI"
printf 'x' >> "$OWN/shimx64.efi"
dpkg -i /root/stub.deb > /dev/null 2>&1
check "BOOTX64.EFI is untouched" "[ \"\$(cat $BOOT/BOOTX64.EFI)\" = 'OpenCore stand-in' ]"
cp /root/shim.orig "$OWN/shimx64.efi"
dpkg -r selvara-stub > /dev/null 2>&1

echo "== final: leave a good fallback for the boot test"
rm -rf "$BOOT" "$STATE"
reinstall
check "BOOTX64.EFI is the original shim" "[ \"\$(sum $BOOT/BOOTX64.EFI)\" = \"\$(sum /root/shim.orig)\" ]"
sync

if [ "$failed" = 0 ]; then
    echo "RESULT: all ok"
else
    echo "RESULT: failed"
fi
