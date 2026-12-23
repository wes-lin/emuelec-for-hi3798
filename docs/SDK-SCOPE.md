# SDK scope, provenance, and publication boundary

For the legacy 4.4 workflow, this workspace records the HiSTBLinux SDK as a Git submodule at commit
`fd20f78ab02934e71474dbb1d933c6ec911b01c9`. The SDK is fetched directly from
its public upstream repository. Its files are not copied into this project's
Git object database and are not relicensed under 0BSD.

The checkout is the complete upstream tree needed by the build, including the
vendor cross-toolchain, kernel/BSP sources, Mali userspace inputs, host tools,
and examples. A clean checkout does not include this project's generated
`out/`, rootfs, images, caches, logs, or device backups; those are built locally
and remain ignored.

The upstream SDK contains security-sensitive example areas and vendor tooling,
including CA/OTP/HDCP/DRM provisioning samples, sample certificates/keys, and
Windows flashing utilities. They are not used by this EmuELEC build. Do not
replace sample material with production credentials, do not commit generated
keys, and do not publish device-unique data. Review the SDK's own terms before
redistributing it or any vendor binaries.

The 4.4 workflow changes SDK integration files: `cfg.mak` is
regenerated from the pinned board config with the target-specific rootfs size
(MV100: p9 / 6846 MiB, MV200: p8 / 512 MiB, after the 4 MiB p7 deviceinfo partition), `rootbox.mak` receives a
target-owned patch to compose the EmuELEC overlay
(MV100: `port/patches/SDK-rootbox-HiSTB.patch` for the SPC050 tree,
MV200: `port/sdk-configs/hi3798mv200/SDK-rootbox-HiSTB.patch` for the
SPC060-2 tree, whose `rootbox.mak` has an extra `CFG_HI_ROOTFS_STRIP` block).
Bootstrap verifies the exact SDK commit and config SHA-256 first, and the
integration step verifies every installed config and patch SHA-256 before
touching the SDK tree. Build scripts create ordinary files only and never
access or flash a device.

## 6.12 kernel series

For MV200, the [unified build](BUILD.md#mv200--linux-612) delegates to the
side-by-side `HiSTBLinuxV100R005C00SPC060-6.12` SDK. This SDK is not the pinned
submodule, and the build does not fetch or initialize it. MV100 remains 4.4-only.

The SDK owns the `histb-common-v1` kernel, DTB, modules, firmware, fastboot,
and bootargs, and produces and validates them as a matched set. The device
tree reserves MMZ, so the 6.12 bootargs do not need `mmz=`. EmuELEC stages
the common artifacts and checks the matching kernel release and module
vermagic before assembling `/kmod`; it no longer builds a separate kernel
or owns a competing 6.12 bootargs template.

EmuELEC still assembles its BusyBox rootfs with the SDK extfs tooling and
keeps the rootfs size and eMMC partition description aligned. The SDK image
packager consumes the audited rootfs and common platform artifacts; any
requested ROMs are added only to the separate USB/TF whole-disk output.
Do not commit build outputs, vendor binaries, or device backups here.
