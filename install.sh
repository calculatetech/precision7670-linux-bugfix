#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

finish_install() {
    status=$1
    if [ "${rebuild_pending:-}" = yes ]; then
        for path in "$archive" "$hook_path"; do
            previous=$work/previous/${path##*/}
            if [ -e "$previous" ] || [ -L "$previous" ]; then
                mv -fT -- "$previous" "$path"
            else
                rm -f -- "$path"
            fi
        done
        # A hard link may still refer to the same inode if the rebuild stopped early.
        if ! [ "$boot_backup/initrd" -ef "$image" ]; then
            mv -fT -- "$boot_backup/initrd" "$image"
        fi
        printf '%s\n' "Restored the previous boot image and ACPI hook after the rebuild failed." >&2
    fi
    rm -rf -- "$work" "${boot_backup:-$work}"
    exit "$status"
}

action=${1:-install}
[ "$#" -le 1 ] || die "Usage: $0 [install|uninstall]"
case "$action" in
    install|uninstall) ;;
    *) die "Usage: $0 [install|uninstall]" ;;
esac
[ "$(id -u)" = 0 ] || die "Run this command with sudo."
command -v update-initramfs >/dev/null || die "This project requires initramfs-tools."

config=/etc/initramfs-tools/update-initramfs.conf
update_initramfs=yes
if [ -r "$config" ]; then
    . "$config"
fi
[ "$update_initramfs" != no ] || die "Enable initramfs updates in $config before continuing."
[ -w /boot ] || die "/boot must be writable to rebuild its initramfs images."

hook=precision-7670-tpts-48
hook_path=/etc/initramfs-tools/hooks/$hook
rule=99-precision-7670-touchpad-wakeup.rules
archive=/etc/initramfs-tools/precision-7670-bios-1.43.0.cpio

if [ "$action" = uninstall ]; then
    rm -f "$hook_path" "$archive" "/etc/udev/rules.d/$rule"
    update-initramfs -u -k all
    udevadm control --reload-rules
    printf '%s\n' "Removed the fixes. Reboot to load the rebuilt initramfs and reset wake policy."
    exit 0
fi

[ "$(cat /sys/class/dmi/id/product_name)" = "Precision 7670" ] &&
    [ "$(cat /sys/class/dmi/id/bios_version)" = 1.43.0 ] ||
    die "This fix requires a Dell Precision 7670 with BIOS 1.43.0."

lockdown=/sys/kernel/security/lockdown
[ -r "$lockdown" ] || die "Cannot verify kernel lockdown status at $lockdown."
grep -Fq '[none]' "$lockdown" || die "Kernel lockdown blocks ACPI table overrides."

kernel=$(uname -r)
image=/boot/initrd.img-$kernel
case "$kernel" in
    *-generic) ;;
    *) die "Boot an Ubuntu generic kernel before installing." ;;
esac
linux-version compare "$kernel" ge 7.0.0-48-generic &&
    grep -qx 'CONFIG_ACPI_TABLE_UPGRADE=y' "/boot/config-$kernel" &&
    [ -f "$image" ] ||
    die "The running kernel needs an existing initramfs and ACPI table upgrade support."

src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d /etc/initramfs-tools/.precision-7670.XXXXXXXX)
boot_backup=
rebuild_pending=no
trap 'finish_install "$?"' EXIT
trap 'exit 1' HUP INT TERM

table=kernel/firmware/acpi/DSDT.aml
mkdir -p "$work/${table%/*}"
python3 -I "$src/patch-dsdt.py" /sys/firmware/acpi/tables/DSDT "$work/$table"
touch -d @0 "$work/$table"
(
    cd "$work"
    printf '%s\n' "$table" | cpio --quiet --reproducible -o -H newc > override.cpio
)
chmod 0600 "$work/override.cpio"
install -m 0755 "$src/$hook" "$work/$hook"

mkdir "$work/previous"
for path in "$archive" "$hook_path"; do
    if [ -e "$path" ] || [ -L "$path" ]; then
        cp -a -- "$path" "$work/previous/"
    fi
done
# A bootloader hook can fail after update-initramfs replaces the image.
boot_backup=$(mktemp -d /boot/.precision-7670.XXXXXXXX)
ln "$image" "$boot_backup/initrd" 2>/dev/null || cp -a -- "$image" "$boot_backup/initrd"
rebuild_pending=yes
mv -f "$work/override.cpio" "$archive"
mv -f "$work/$hook" "$hook_path"
update-initramfs -u -k "$kernel"
rebuild_pending=no

install -m 0644 "$src/$rule" "/etc/udev/rules.d/$rule"
udevadm control --reload-rules
udevadm trigger --action=change --subsystem-match=i2c --sysname-match=i2c-VEN_0488:00 --settle
printf '%s\n' "Installed the fixes. Reboot into $kernel to load the ACPI override."
