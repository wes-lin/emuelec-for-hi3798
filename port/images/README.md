# 离线镜像工具

这些工具在构建主机上运行，操作离线镜像：

| 工具 | 用途 |
| --- | --- |
| `normalize-rootfs-image.sh` | 规范化并审计 SDK sparse ext4 镜像 |
| `rootfs-image-lib.sh` | 共享宿主 libsparse 构建辅助脚本；以 source 方式引入，不直接执行 |
| `sparse2raw.py` | 将 Android sparse 镜像展开为 raw 文件 |
| `split-android-sparse-raw-chunks.py` | 将 sparse 镜像切成有大小上限的传输分块 |
| `check_sparse_ext4.py` | 安装到厂商 SDK 的兼容性检查器 |
| `assemble_user_area.py` | 从 raw 分区镜像组装完整 user area |

扩容 inode 检查与修复工具为 `../checks/check-ext4-resize.py`。

> 6.12 主线的 eMMC 分区包与 USB/TF 整盘镜像改由 SDK 公共打包器
> `scripts/images/package.py` 生成；本目录的 `assemble_user_area.py` 仍是
> 4.4 历史布局的离线组装工具。

## 完整镜像组装（4.4 历史布局）

`assemble_user_area.py` 只创建普通文件，不包含刷写实现，并拒绝覆盖已有输出。
支持两种已验证布局：

| `--target` | 目标 | 分区 | 输出大小 |
| --- | --- | --- | --- |
| `mv100`（默认） | EC6108V9C / Hi3798MV100 | p1–p9 | 7456 MiB |
| `mv200` | Hi3798MV200 / Hi3798MV2DMO | p1–p8 | 562 MiB |

输入必须是已展开为 raw、大小准确的镜像：MV100 为 1、1、4、4、4、20、64、512、
6846 MiB；MV200 为 1、1、4、4、4、32、4、512 MiB。p7 deviceinfo 记录为 512 KiB，
组装器把它放在 46 MiB 处，其余 4 MiB 填 `0xFF`。Android sparse ext4 输入需先用
兼容的 `simg2img` 展开。MV100 只提供 p1–p8，MV200 只提供 p1–p6，且须来自同一
板型布局的合法备份；p7 用新生成的 deviceinfo，最后分区用新构建的 rootfs。

```sh
python3 images/assemble_user_area.py --target mv100 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 p7.raw --p8 p8.raw --p9 p9.raw \
  --output EC6108V9C-user-area.raw
```

```sh
python3 images/assemble_user_area.py --target mv200 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 deviceinfo.img --p8 rootfs.raw \
  --output Hi3798MV200-user-area.raw
```

MV200 八分区表的末尾是无名的 `-(others)` 区域，不是分区镜像，不作为输入。
仅在需要把输出补齐到更大磁盘时使用 `--total-mib`。

结果附带 JSON manifest（schema 2），记录目标配置、各分区及整镜像 SHA-256。
其中不包含分区表、boot0、boot1 和 RPMB。请核对 manifest 并使用另行确认的
恢复/写入流程；本仓库不对写盘授权。
