# precision7670-linux-bugfix

This project fixes a hibernation power-off hang on the Dell Precision 7670. It also disables wake from the built-in I²C touchpad.

The hibernation fix builds an ACPI table override from your laptop’s own firmware table. The installer adds it to the running kernel’s initramfs, the boot image Linux reads before starting the operating system. Ubuntu’s kernel installer uses the same hook for later kernel updates.

## Requirements

- Dell Precision 7670 with BIOS **1.43.0**.
- Ubuntu or Kubuntu with `initramfs-tools`, Python 3, GNU cpio, and udev.
- A running Ubuntu `generic` kernel **7.0.0-48 or later** with `CONFIG_ACPI_TABLE_UPGRADE=y`. Kernel **7.0.0-56** was tested.
- A kernel that permits ACPI table overrides. The installer requires a readable kernel lockdown status and stops if lockdown is active. [Linux kernel lockdown manual](https://man7.org/linux/man-pages/man7/kernel_lockdown.7.html)
- Working swap and resume configuration. This project leaves your sleep settings in place. If you set `HibernateMode=shutdown` while troubleshooting, restore `HibernateMode=platform` before testing.

## Install

```sh
git clone https://github.com/calculatetech/precision7670-linux-bugfix.git
cd precision7670-linux-bugfix
sudo ./install.sh
```

If the boot image rebuild fails, the installer restores the prior boot image and ACPI files.

Reboot into the kernel named by the installer. If you already installed a newer eligible kernel, rebuild its boot image before rebooting. Replace the example version with the full version shown by `linux-version list`.

```sh
sudo update-initramfs -u -k 7.0.0-56-generic
```

The touchpad rule applies immediately and when the driver binds again. Check both fixes after reboot.

```sh
journalctl -b -k --grep='Table Upgrade: override.*DSDT'
cat /sys/bus/i2c/devices/i2c-VEN_0488:00/power/wakeup
```

The log should show a DSDT override. The wake setting should read `disabled`. Save your work and test your normal suspend-then-hibernate cycle. Confirm that the fans stop after hibernation and that powering on restores your session.

## Remove

Run this command from the checkout.

```sh
sudo ./install.sh uninstall
```

The command removes this project’s hook, archive, and wake rule. It rebuilds existing initramfs images for installed kernels. Reboot to load a rebuilt image and let your other wake rules take effect. Any overrides installed through other paths need separate removal.

**Before updating the BIOS**, uninstall the fix. The hook checks the BIOS when building an image. Existing boot images keep their embedded override until they are rebuilt.

## How it works

The firmware’s `_PTS` method calls `TPTS` during the transition to hibernation. On affected systems the Thunderbolt branch drops its PCIe link and Linux can abort the power-off transition. The generator checks the known DSDT layout, renames the three `TPTS` references to `ZTPS`, and updates the table revision and checksum. The hook places the result in an uncompressed archive before the main initramfs.

The workaround follows the investigation on the related Precision 7770. [Ubuntu bug #2175509](https://bugs.launchpad.net/ubuntu/+source/linux/+bug/2175509) · [Linux ACPI table override documentation](https://docs.kernel.org/admin-guide/acpi/initrd_table_override.html)

Run `python3 tests/test_patch_dsdt.py` to test the generator with synthetic data.
