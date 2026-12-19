# 7-Zip（第三方组件）

本目录存放 MH Space Pro 随包分发的 7-Zip 命令行程序所需的授权材料。

## 组件信息

| 项目 | 内容 |
| --- | --- |
| 名称 | 7-Zip（命令行程序 `7zz`） |
| 版本 | 25.01 |
| 著作权人 | Igor Pavlov，Copyright (C) 1999-2025 |
| 许可证 | GNU LGPL 2.1 或更高版本；其中 RAR 相关代码另受 unRAR license restriction 约束；Zstd / LZFSE / Xxh64 等个别文件为 BSD 2/3 条款或公有领域 |
| 源码 | `7z2501-src.tar.xz`（本目录内，即 7-Zip 25.01 官方源码包，未做修改） |
| 二进制 | `Resources/7zz`，编译后随 App 分发在 `Contents/Resources/7zz` |

## 授权文件

- `LICENSE.txt` —— 7-Zip 官方 `DOC/License.txt`，原文照录，说明各文件适用的许可证
- `unRarLicense.txt` —— 官方 `DOC/unRarLicense.txt`，unRAR 代码的附加限制原文

## 合规说明

- 本项目**不修改** 7-Zip 源码，仅编译为独立可执行文件 `7zz` 并随 App 一起分发，通过子进程调用，不与主程序链接。
- LGPL 要求的源码可获取性由本目录的源码包满足；许可证全文见本目录两个文本文件。
- RAR 相关代码受 unRAR 限制约束：本项目仅用 7-Zip 解压 RAR，不提供创建 RAR 的能力。
- 以上文本均为第三方原始文件，版权归各自权利人，不适用本项目的版权声明。
