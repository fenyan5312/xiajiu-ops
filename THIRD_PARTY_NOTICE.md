# 第三方组件与许可说明

本仓库不包含任何第三方源码。构建前由 fetch-upstream.sh 按固定 sha256 从上游获取，因此再分发本仓库本身不构成上游源码的分发。

## 上游清单

| 文件名 | 来源 | 版本 | 许可 | sha256（前 8 位） |
|---|---|---|---|---|
| zeyuyun-tools-1.3.0.sh | zeyuyun.com 面板「服务器工具」 | 1.3.0 | **未声明许可** | 682ec2b5 |
| mirror.sh | zeyuyun.com 面板「服务器工具」 | 2.0.0 | **未声明许可** | 61d0e96b |
| zeyuyun-disk-grow-1.0.0.sh | zeyuyun.com 面板「服务器工具」 | 1.0.0 | **未声明许可** | b54d9488 |
| NetQuality-net.sh | github.com/xykt/NetQuality（Net.Check.Place） | v2026-09-01 | AGPL-3.0 | 6c40fe1a |
| IPQuality-ip.sh | github.com/xykt/IPQuality（IP.Check.Place） | v2026-11-27 | AGPL-3.0 | 5dd9e105 |

## 使用前提

- 前三个脚本来自第三方商业面板，未声明任何许可：仅限在自有服务器上自用；不要基于本仓库对外提供下载、镜像或商业服务；对外使用请先联系原站点取得授权。
- 后两个脚本为 AGPL-3.0：本项目对其所做的修改以补丁形式记录在 patches/localize.py（可逐条审计）；若把本项目部署为对外网络服务，需同时按 AGPL 提供对应源代码；许可证全文由 fetch 脚本随上游落盘到 vendor/，本仓库不内嵌。

## 本项目自身代码

bin/、src/、patches/、libsrc/、build.sh、pack.sh、tests/、文档 —— 作者保留所有权利，未授权请勿转载或商用。使用本工具造成的任何后果由使用者自行承担。
