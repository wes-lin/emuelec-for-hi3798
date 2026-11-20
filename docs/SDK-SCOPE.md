# SDK scope, provenance, and publication boundary

This workspace records the HiSTBLinux SDK as a Git submodule at commit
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

The supported workflow changes only a few SDK worktree files: `cfg.mak` is
regenerated from the pinned board config with the target-specific rootfs size
(MV100: p9 / 6846 MiB, MV200: p7 / 512 MiB), `rootbox.mak` receives a
target-owned patch to compose the EmuELEC overlay
(MV100: `port/patches/SDK-rootbox-HiSTB.patch` for the SPC050 tree,
MV200: `port/sdk-configs/hi3798mv200/SDK-rootbox-HiSTB.patch` for the
SPC060-2 tree, whose `rootbox.mak` has an extra `CFG_HI_ROOTFS_STRIP` block).
Bootstrap verifies the exact SDK commit and config SHA-256 first, and the
integration step verifies every installed config and patch SHA-256 before
touching the SDK tree. Build scripts create ordinary files only and never
access or flash a device.

## 6.12 kernel series

The MV200 target can build against a second, side-by-side SDK tree containing
the ported `linux-6.12.y` kernel
(`HiSTBLinuxV100R005C00SPC060-6.12`). It is selected with
`HISTB_KERNEL_SERIES=6.12` plus `HISTB_SDK_ROOT` pointing at that tree; the
default remains `4.4` with the pinned submodule, and MV100 rejects `6.12`.

With `6.12` the integration step installs `emmc_bootargs-6.12.txt` (the device
tree reserves MMZ, so no `mmz=` argument), and the pipeline builds
`hi_kernel.bin` from `source/kernel/linux-6.12.y`. Kernel and module outputs
stay under `${HISTB_WORK_ROOT}/build/kernel-612/`, outside the vendor `out/`
tree, so an SDK rebuild cannot silently substitute a 4.4 kernel for a matched
6.12 pair. The kernel release and module vermagic are audited before the
modules are copied into `/kmod`.

The 6.12 tree stays SDK-owned: the board configuration is not replaced, but two
rootfs facts are pinned to the profile because they decide the image the build
emits and the table HiBurn loads. `make extfs` takes both the ext4 size and the
`rootfs_<size>M.ext4` filename from `CFG_HI_EMMC_ROOTFS_SIZE`, so a stale value
produces an image `env.sh` never looks for; and
`configs/hi3798mv200/prebuilts/emmc_partitions.xml` is copied verbatim into the
partition package, so its rootfs `Length`/`SelectFile` must match too. Only
those keys and that one row are rewritten.

The 6.12 SDK tree is not part of the pinned submodule and is not downloaded by
this project's bootstrap; place it inside `HISTB_WORK_ROOT` yourself and do not
commit its output, generated images or vendor binaries here.
