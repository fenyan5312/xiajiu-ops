# 来源与改动说明（provenance）

> 产品名：**筱玖运维助手 V1.0**（命令名仍为 `ops`）；源码工程目录名仍为 `ops-toolkit`。下文"ops-toolkit"均指源码工程。

## 上游

| 文件 | 上游路径 | 版本 | sha256 |
|---|---|---|---|
| `vendor/zeyuyun-tools-1.3.0.sh` | `/plugins/addons/finance_ops_assistant/assets/scripts/zeyuyun-tools-1.3.0.sh` | 1.3.0 | `682ec2b5eeae42bc15230bccff4105f39c7dae11ba2ec772b6d28b3660f95d0b` |
| `vendor/mirror.sh` | `/plugins/addons/finance_ops_assistant/mirror.sh` | 2.0.0 | `61d0e96bc28c9370791904e4f287b268a88dc2b416b97d34456d2ce83f1ec62a` |
| `vendor/zeyuyun-disk-grow-1.0.0.sh` | `/plugins/addons/finance_ops_assistant/assets/scripts/zeyuyun-disk-grow-1.0.0.sh` | 1.0.0 | `b54d94885ce831cc1760a6f634aa49ef419495a1eb126abff2b98511aed8981e` |
| `vendor/NetQuality-net.sh` | `https://Net.Check.Place` → `raw.githubusercontent.com/xykt/NetQuality/main/net.sh` | v2026-09-01 | `6c40fe1ae40d969255cb63075c94882733b82ba43831341eb1aadeea7b1fbfcd` |
| `vendor/IPQuality-ip.sh` | `https://IP.Check.Place` → `raw.githubusercontent.com/xykt/IPQuality/main/ip.sh` | v2026-11-27 | `5dd9e105cbf39bcbcf4143339ae9c2a6335a123690135097847e8b39b9c2a8ea` |

NetQuality 与 IPQuality 均采用 **AGPL-3.0**（许可证全文由 `fetch-upstream.sh` 随上游落盘（`vendor/NetQuality-LICENSE.txt`、`vendor/IPQuality-LICENSE.txt`））。按 AGPL 要求：本目录保留了修改前原件、修改点在 `patches/localize.py` 的 `NETQ_RULES` / `IPQ_RULES` 中逐条可查、许可证随上游获取。若将来以网络服务形式对外提供本修改版，需同时提供对应源码。

- 来源站点：`https://www.zeyuyun.com/addons?_plugin=29&_controller=server_tools&_action=index`（站点名：泽御云 zeyuyun.com）
- 抓取时间：2026-12-07。三个文件的 sha256 与站点页面公布的校验值逐一比对一致。
- 本仓库不保存上游源码：`vendor/` 已被 `.gitignore` 排除，构建前由 `fetch-upstream.sh` 按固定 sha256 拉取并生成 `vendor/MANIFEST.sha256` 校验清单。

## 怎么从页面拿到的（可复现）

页面本身只给一段"复制即执行"的命令，真正的脚本地址写在页面内嵌的配置 JSON 里：

1. 登录后在浏览器打开 `server_tools` 页面，页面内嵌配置含 `mirrorScript` / `growScript` / `scriptPath` 三个字段（各自的 `path` 与 `sha256`）。
2. `scriptPath` 指向 `zeyuyun-tools-1.3.0.sh`，其 `tools` 字段列出全部子功能：`inspect mirror time mount network health btpanel onepanel grow`。
3. 三个 `path` 均为公开静态资源，直接取回并按字段里的 `sha256` 校验（本次三个全部一致）。
4. 页面上的"一行命令"用的是同地址 + `sha256sum -c` 校验后再 `bash <临时文件>`，所以**上游的正确用法本身就带哈希校验**；本工具箱把这个校验固化成了 `vendor/MANIFEST.sha256` 与 `ops self-check`。

## 本地化改了什么

补丁全部写在 `patches/localize.py` 的显式替换表里，每条都声明期望命中次数；次数不符 = 上游改版，构建直接失败，不会静默套用旧补丁。改动只有四类：

1. **品牌**：脚本内横幅、帮助文本、注释、临时文件/仓库文件名前缀里的厂商字样 → `ops-toolkit`。
2. **状态路径**：`/var/lib/zeyuyun-*` → `/var/lib/ops-toolkit/*`；锁文件 `/run/ops-toolkit-mirror.lock`。
3. **heredoc 定界符与临时文件前缀**改名（成对替换，不改变解析结构）。
4. **构建期断言**：输出里不允许再出现厂商字样（大小写不敏感），把"品牌是否清干净"变成可验证的构建条件。

## 本地化没改什么

- 所有安全校验：root 判定、容器判定、软链接/权限检查、路径白名单、并发修改检测、确认短语（`YES <动作>`）。
- 所有事务逻辑：快照 → 原子写入 → 失败回滚、备份清单格式、恢复时"配置已被后续修改则拒绝覆盖"。
- 所有探测与规划逻辑：镜像元数据可达性、分区/文件系统规划、fstab 校验。
- 不新增任何网络回调、不上报、不引入远端执行（原脚本本身也声明"never downloads/executes other scripts"）。

## NetQuality / IPQuality 的本地化（同一套 scrub 策略）

| # | 上游行为 | 改动 |
|---|---|---|
| 1 | 从 raw.githubusercontent 拉 `ref/ad*.ans` 渲染广告 | `show_ad` 一进来就 `ADLines=0; return 0`，不再发起请求 |
| 2 | `curl hits.xykt.de/net?action=hit` 计数 | 置空，不外联统计 |
| 3 | `curl nxtrace.org/nt | bash` 管道安装 nexttrace | 改成提示文字，不执行远端脚本 |
| 4 | 交互菜单 `eval "bash <(curl -sL Check.Place) -N"` | `exec bash "$0" -N`（本地重跑） |
| 5 | 帮助文本 / 报告头里的自荐命令 | 改为 `ops netq` |
| 6 | bash 过旧时提示去跑远端升级脚本 | 改为说明文字 |

包外还有两道闸（在 `bin/ops`，不是补丁）：默认加 `-n`（不装依赖）与 `-p`（不上传报告）；只有显式 `--install-deps` 才会走上游装依赖路径。

IPQuality 的补丁与之同构（6 处：溯源行、关广告、关 `hits.xykt.de/ip`、帮助文本 3 处、报告头 2 处、bash 升级提示）；它本身没有"交互菜单重跑远端脚本"和 nexttrace 管道安装，因此没有对应改动。

## 为什么没有收「融合怪」（spiritLHLS/ecs）

用户提到的"整体 VPS 评测（怪兽/融合怪）"确实存在（`spiritLHLS/ecs`，MIT，7k+ star）。核查后**没有**把它 vendor 进来，原因是它自带：

- 启动即 `cd /root`，并按需自行 `yum/apt install` 一批包（无确认）；
- 自动检查更新并从 raw.githubusercontent 覆盖自身；
- 每次运行向 `hits.spiritlhl.net` 上报统计；
- 内置多个第三方二进制（besttrace 等）与 CDN 加速域名。

这些行为与本工具箱"默认只读、零意外、可复盘"的定位冲突。替代方案是自研 `ops vps`：同等维度的硬件速测（CPU 单核/多核、内存、磁盘、下载），不装包、不上报、不自动更新；网络与 IP 质量交给 `ops netq`。需要融合怪原版时，在裸服务器上单独跑它即可，不必混进本工具箱。

## 我们在外部新增的层（不是补丁）

`bin/ops`、`etc/ops.conf`、`install.sh`、`build.sh`、`tests/smoke.sh` 都是本工具箱原创，上游没有：

- 子命令统一入口（原上游是三个独立脚本 + 网页上"复制一行执行"）。
- 安全默认值：上游 v2 换源脚本**默认直接改配置**；这里改成默认 `--check`。
- 全局配置、操作日志、自检、冒烟测试。

## 许可与使用范围

上游脚本未明示开源许可，仅按"可获取的运维脚本"用于自有服务器运维参考；本仓库不做对外再分发。如需对外发布，请先与上游站点确认授权。
