# Hi3798MV200 target-owned SDK configuration set

The upstream HiSTBLinuxV100R005C00SPC060 tree ships a 32-bit / 384 MiB default
configuration for `hi3798mv2dmo_hi3798mv200_cfg.mak`. The device this port
targets runs the verified 64-bit eight-partition layout instead, so
`tools/histb/prepare-sdk-integration.sh` installs the files in this directory
over the pinned SDK tree before `make` runs.

| File                                     | Installed as                                            | Purpose                                                                                                |
| ---------------------------------------- | ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `hi3798mv2dmo_hi3798mv200_64bit_cfg.mak` | `sdk/cfg.mak`                                           | 64-bit AArch64 user space, eMMC only, 512 MiB rootfs                                                   |
| `emmc_partitions.xml`                    | `sdk/configs/hi3798mv200/prebuilts/emmc_partitions.xml` | eight partitions, p7 deviceinfo (46 MiB + 4 MiB), rootfs at `p8` (50 MiB + 512 MiB)                    |
| `emmc_bootargs.txt`                      | `sdk/configs/hi3798mv200/prebuilts/emmc_bootargs.txt`   | `root=/dev/mmcblk0p8`, matching `blkdevparts` with `4M(deviceinfo)`                                    |
| `SDK-rootbox-HiSTB.patch`                | `sdk/rootbox.mak` (applied)                             | EmuELEC overlay hook; SPC060-2 adds a `CFG_HI_ROOTFS_STRIP` block that the SPC050 patch does not match |

`emmc_bootargs.txt` does not set `ethaddr` or `ipaddr`; the MAC address comes
from the p7 deviceinfo partition (`histb-deviceinfo`). Do not commit a device MAC
address or site IP address here.

One kernel setting is adjusted in place instead of being shipped as a file:
`prepare-sdk-integration.sh` rewrites `CONFIG_USB_XHCI_PLATFORM`,
`CONFIG_USB_EHCI_HCD_PLATFORM` and `CONFIG_USB_OHCI_HCD_PLATFORM` from `=m` to
`=y` in both `source/kernel/linux-4.4.y.patch/arch/arm64/configs/hi3798mv200_defconfig`
and `source/kernel/linux-4.4.y/arch/arm64/configs/hi3798mv200_defconfig`, then
asserts the result. The USB boot path mounts the rootfs _from the stick_, so
those host drivers cannot be modules — the `.ko` files would live on the very
filesystem the kernel is trying to mount and boot stops at
`VFS: Unable to mount root fs`.

SHA-256 values live in `port/env.sh` (`HISTB_SDK_TARGET_CONFIG_*`,
`HISTB_SDK_EMMC_*` and `HISTB_SDK_ROOTBOX_PATCH_*`) and are re-verified on
every build. Recompute them with `sha256sum` after any intentional change.
