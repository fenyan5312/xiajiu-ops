# 筱玖运维助手 V1.0 用法手册（命令仍为 ops）

`ops <命令> [参数...]`。没有权限时会明确说"未修改"，而不是报一半错就停。

---

## 0. 菜单模式（单文件 `dist/ops.sh`）

```
bash ops.sh          # 无参数 -> 菜单
ops                  # 装到 /usr/local/bin 后，无参数也是菜单
```

两级数字菜单，任何一级输入 `0` 返回上一级：

```
1) 巡检 · 看现状      1 一键巡检 · 2 系统概览 · 3 运行状态 · 4 网络与端口
2) 网络与 IP 质量     1 IP 质量 · 2 网络体检 · 3 两个一起 · 4 JSON · 5 允许装依赖
3) 硬件性能评测       1 快速 · 2 跳过网络 · 3 完整(硬件+IP+网络) · 4 自定义数据量 · 5 JSON
4) 软件源             1 只读检测 · 2 阿里云 · 3 清华 · 4 中科大 · 5 官方 · 6 Python 引擎
5) 磁盘与挂载         1 扩容检查 · 2 扩容进度 · 3 执行扩容 · 4 挂载规划 · 5 执行挂载
6) 时间同步           1 查看状态 · 2 启用校时
7) 工具箱             1 自检 · 2 日志 · 3 配置 · 4 版本 · 5 安装到系统 · 6 清缓存
0) 退出
```

规则：

- **改机项先只读预演**，看到计划后输入 `y` 才会执行；直接回车等于取消。
- 菜单只负责"选"，实际执行的仍是 `ops` 子命令，所以同样的操作在命令行里也能用 `--apply` 复现。
- 非交互环境（管道、CI）直接带参数用命令形式，不会进菜单。

## 1. 三条规矩（比命令更重要）

1. **默认只读。** 不带 `--apply` 一律不动系统；`--dry-run` 永远压过 `--apply`；只读命令带 `--apply` 会直接退出（rc=2），不静默忽略。
2. **改机前先想退路。** 换源/恢复有自动备份目录（`/var/lib/xiajiu-ops/…`）；扩容/挂载要自己先做快照。
3. **看不清就先只读。** 任何一个改机命令去掉 `--apply` 就能先看到它打算改哪几个文件。

---

## 1. 巡检（只读）

```bash
ops inspect          # 发行版 / 架构 / lsblk / df / timedatectl
ops health           # 负载、内存、磁盘、inode、失败服务
ops network          # ip addr / route / ss -lntup / resolv.conf
ops doctor           # 三段一起跑，适合上线前、故障时先摸清现场
```

`doctor` 输出会分节打印，全部只读。

## 2. 软件源

```bash
ops mirror                          # 自动探测最优源，只出方案（--check）
ops mirror --source aliyun          # 指定阿里云
ops mirror --source official        # 回到官方源
ops mirror --source auto --apply    # 真换（root）
```

- 默认引擎 `native`（事务式 bash）：先探测元数据可达性 → 快照 → 原子写入 → 刷新索引校验 → 失败自动回滚。
- `--engine py`：改用 Python 引擎，支持 Oracle Linux 与 CentOS 7（py2.7 兼容入口）；对 deb822（Ubuntu 24.04 的 `.sources`）识别能力弱于 native。
- 只保留发行版签名校验，**不安装、不升级软件**。

## 3. 时间同步

```bash
ops time              # 看当前 timedatectl 状态与计划启用的服务
sudo ops time --apply # 启用已安装的 chrony / systemd-timesyncd
```

不强制跳变时间、不改时区；检测到其他 NTP 服务在跑会拒绝叠加。

## 4. 数据盘挂载

```bash
ops mount --device /dev/vdb                          # 只预览：分区/UUID/fstab 计划
sudo ops mount --device /dev/vdb --directory /www --apply
```

- 默认目录取自配置 `OPS_DEFAULT_DIR`（默认 `/www`）。
- 写入前校验设备、UUID、挂载点；只改 fstab 里受管的那一行。

## 5. 配置回滚

```bash
ops restore --backup /var/lib/xiajiu-ops/tools/20261207T041500Z-ab12cd34   # 预览差异
sudo ops restore --backup <同一目录> --apply                                # 执行
```

只认本工具自己生成的备份目录；配置被后续改过会拒绝覆盖。

## 6. 原数据盘扩容

适用场景：**同一块盘已经从 40G 升到 70G，但 `/www` 还是 40G**。不是加新盘。

```bash
ops disk check --target /www          # 只读：核对设备、分区、文件系统
ops disk status --target /www         # 看上次执行到哪一步（断点记录）
sudo ops disk apply --target /www --install-deps
```

- 先快照，再扩分区与 ext4/xfs；**不格式化、不卸载、不自动重启**。
- 分区扩了但文件系统失败时保留记录，不自动缩回——先看 `ops disk status`。
- `--install-deps` 只在你确认 y/yes 后才从现有软件源装缺的依赖。

## 7. 硬件性能速测

```bash
ops vps                                  # 默认：CPU 3 秒/项、磁盘 256MiB、下载 25MiB
ops vps --size 128 --seconds 2 --no-net   # 更短、不测网络
ops vps --json --out /root/vps.json       # 机器可读 + 落盘
ops vps --full                            # 跑完硬件再跑一遍 IP 质量体检
```

测什么：

| 项 | 方法 | 说明 |
|---|---|---|
| 系统 | /etc/os-release、/proc、systemd-detect-virt | 发行版、内核、虚拟化、CPU 型号、内存、根分区 |
| CPU 单核 | Python hashlib sha256 循环，测 3 秒 | 不依赖编译器，任何机器都能测 |
| CPU 多核 | 起 N 个子进程同时测，累加吞吐 | 顺便算扩展比（多核/单核） |
| CPU 整数 | sysbench（有就测） | 没有就写「未测」 |
| 内存带宽 | dd 写/读 /dev/shm | /dev/shm 不可写则写「未测」 |
| 磁盘 | fio（有就用）否则 dd 兜底 | 默认目录 /var/tmp，数据量 256MiB；缺 fio 时无 4k 随机 |
| 网络 | curl 下载 Cloudflare 测速文件 | 只下载不上传；--no-net 关闭 |

安全边界：不装软件、不改配置、不上报；临时文件在 finally 里删除（--keep 可保留）。

## 8. IP 质量 / 网络体检

两个脚本同源（xykt），分工不同：**ipq 看"这个 IP 干不干净、能不能解锁"；netq 看"这条线路快不快、怎么走"**。

```bash
ops ipq -4            # IP 质量：风险评分、IP 类型、邮件端口、流媒体/AI 解锁
ops netq              # 默认：-n -p（不装依赖、不上传、无报告链接）
ops netq -4 -L        # 只测 IPv4、低数据模式（跳过测速）
ops netq --json       # JSON 输出
ops netq --install-deps   # 允许按上游逻辑装缺失依赖（会先提示确认）
ops netq -- -h        # 上游帮助（全部参数）
```

看什么：IP 类型（家宽/机房/代理）、风险评分、邮件端口、流媒体与 AI 服务解锁、三网 TCP 延迟、路由、测速。

本地化差异（相对上游 `bash <(curl -sL Net.Check.Place)`）：

| 上游行为 | 本工具箱 |
|---|---|
| 每次运行拉 ad*.ans 渲染广告横幅 | 关闭，不访问广告资源 |
| 上报 `hits.xykt.de` 计数器 | 关闭，不外联统计 |
| 缺依赖时提示后 `curl nxtrace.org/nt \| bash` | 不执行远端管道脚本，只提示自行安装 |
| 交互菜单 `eval` 拉远端脚本重跑 | 改为本地自调用 `exec bash "$0"` |
| 默认上传报告到 upload.check.place | 默认 `-p`：不上传、不生成链接 |
| 默认检查系统并装依赖 | 默认 `-n`：不动系统，缺依赖就少测一项 |

注意：`netq` 本身要访问多个第三方 IP 信息/解锁检测接口（这是功能必需），但这些请求不带你的账号信息；结果默认只留在本机。

## 9. 工具箱自身

```bash
ops self-check                 # 引擎哈希 / python / bash / 日志目录 / 状态目录
ops version
ops path                       # 安装目录、配置文件、日志、状态
ops config show
ops config get OPS_MIRROR_SOURCE
ops config set OPS_DEFAULT_DIR /data
ops log -n 100                 # 看最近 100 行操作日志
ops log --clear
```

---

## 配置

查找顺序（先命中先用）：

1. `--config <文件>`
2. `$OPS_CONF`
3. `/etc/xiajiu-ops/ops.conf`（安装时生成）
4. `<安装目录>/etc/ops.conf`
5. `~/.config/xiajiu-ops/ops.conf`（非 root 时 `config set` 写这里）

可用键：

| 键 | 默认 | 含义 |
|---|---|---|
| `OPS_STATE_DIR` | `/var/lib/xiajiu-ops` | 备份、扩容记录 |
| `OPS_LOG_DIR` | `/var/log/xiajiu-ops` | 操作日志 |
| `OPS_LOG` | `1` | 是否写日志 |
| `OPS_DEFAULT_DIR` | `/www` | 挂载/扩容默认目录 |
| `OPS_MIRROR_SOURCE` | `auto` | 默认镜像 |
| `OPS_PYTHON` | 空 | 指定解释器（空=引擎自动探测） |

环境变量 `OPS_YES=1` 等价于每次带 `--yes`（仅影响免交互确认，不绕过系统/备份/回滚校验）。

## 日志

- 路径：`$OPS_LOG_DIR/ops-YYYYMMDD.log`；目录不可写时退到 `~/.local/state/xiajiu-ops/log`。
- 每次执行先写一行 `[时间] user=… cwd=… :: 命令`，再接引擎输出。
- `--no-log` 可关掉单次记录。

## 退出码

| 码 | 含义 |
|---|---|
| 0 | 成功（只读命令 = 检查完成） |
| 1 | 引擎判定不可继续（系统不支持、校验失败、探测失败） |
| 2 | 参数/命令用法错误，或只读命令被要求改机 |
| 127 | 缺基础命令（curl/wget/工具链） |

## 故障排查

- `ops: 引擎缺失` → 没构建：在安装目录跑 `./build.sh`。
- `需要 python3（3.5+）` → CentOS 7 可用 `/usr/libexec/platform-python`；换源也可 `--engine py`。
- `路径含软链接或非 root/不安全权限` → 配置目录权限不对（上游保护），先 `ls -ld /etc/apt`。
- `容器环境只支持检测，拒绝修改` → 在容器里跑改机命令会被拒，属预期。
- `自检发现 N 项问题` → 看 `ops self-check` 明细；哈希不一致就重新 `./build.sh` 或重装。
