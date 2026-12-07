# 筱玖运维助手 V1.0

服务器运维脚本集，本地化构建的**统一 CLI**。一个 `ops` 命令覆盖巡检、换源、校时、挂载、配置回滚、原数据盘扩容。

- 来源：zeyuyun.com 面板「服务器工具 / 脚本工具箱」（plugin `finance_ops_assistant`）三个脚本，2026-12-07 抓取，sha256 与站点公布值逐一核对一致。
- 本地化做了什么：去掉厂商品牌与站点耦合、统一成子命令 CLI、把"默认直接改机"改成"**默认只读，改机必须 `--apply`**"、加全局配置 / 操作日志 / 自检 / 冒烟测试。
- **没动**：任何安全校验、事务写入、备份回滚、元数据探测逻辑（逐条补丁可审，见 `patches/localize.py`）。

## 30 秒上手

```bash
# 第一次构建前先取上游脚本（本仓库不存第三方源码）
./fetch-upstream.sh

# 直接跑（不用安装）
./build.sh
./bin/ops help
./bin/ops doctor            # 巡检：系统 / 运行状态 / 网络 一次跑完

# 装到全局（/opt/xiajiu-ops + /usr/local/bin/ops）
sudo ./install.sh
ops version
```

## 单文件版（推荐：临时服务器 / 不想装目录）

```bash
./pack.sh                        # 生成 dist/ops.sh（约 170 KB，自带全部引擎）
scp dist/ops.sh root@1.2.3.4:/root/
ssh root@1.2.3.4 'bash /root/ops.sh'      # 进交互菜单
```

一个文件就是全部：首次运行自解包到 `~/.cache/xiajiu-ops/<sha>/`（带 sha256 校验），之后复用缓存。

- 不带参数 → 交互菜单：一级选分类（1–7），二级选动作，**任何一级输入 0 返回上一级**
- 带参数 → 直接执行：`ops.sh vps`、`ops.sh ipq -4`、`ops.sh help`
- 菜单里「7) 工具箱 → 5) 安装到系统」会把本文件复制成 `/usr/local/bin/ops`，以后直接敲 `ops`
- 改机动作（换源/挂载/扩容/校时）在菜单里是「先只读预演 → 输入 y 才执行」，和命令行 `--apply` 等价

装完在任何目录都能用：

```bash
ops inspect
ops mirror --source tuna              # 只看方案，不动系统
sudo ops mirror --source tuna --apply  # 真正换源（自动备份 + 原子写入 + 失败回滚）
```

## 命令总表

| 命令 | 改机？ | 说明 |
|---|---|---|
| `ops inspect` | 只读 | 发行版、架构、磁盘、时间概览 |
| `ops health` | 只读 | 负载、内存、磁盘、inode、失败服务 |
| `ops network` | 只读 | 地址、路由、监听端口、DNS |
| `ops doctor` | 只读 | 上面三个一起跑 |
| `ops time` | 只读 | 时间/时区/NTP 状态 |
| `ops mirror` / `ops mirror-check` | 只读 | 软件源探测与换源规划 |
| `ops mount --device /dev/vdb` | 只读 | 挂载规划（只预览 fstab 变化） |
| `ops restore --backup <目录>` | 只读 | 恢复预览（只显示差异） |
| `ops disk check\|status` | 只读 | 原数据盘扩容检查 / 进度 |
| `ops vps` | 只读 | 硬件速测：系统、CPU、内存、磁盘、网络下载 |
| `ops ipq` | 只读 | IP 质量：风险评分、IP 类型、邮件端口、流媒体/AI 解锁 |
| `ops netq` | 只读 | 网络体检：BGP、接入信息、三网延迟、回程路由、测速 |
| `ops time --apply` | **是** | 启用校时服务 |
| `ops mirror --apply` | **是** | 换源并刷新索引 |
| `ops mount --device … --apply` | **是** | 写 fstab 并挂载 |
| `ops restore --backup … --apply` | **是** | 回滚配置备份 |
| `ops disk apply` | **是** | 原盘扩容（不格式化） |
| `ops self-check` / `ops log` / `ops config` / `ops path` / `ops version` | 只读 | 工具自身 |

## 支持的发行版

- Debian 9/10/11/12/13、Ubuntu 18.04/20.04/22.04/24.04/26.04 LTS
- CentOS 7/8、Stream 8/9/10、Rocky 8/9/10、AlmaLinux 8/9/10、Oracle Linux 8/9/10
- 架构：x86_64 / aarch64（换源按发行版 × 镜像 × 架构逐条核实，不猜 `ID_LIKE`、不跨发行版套仓库）
- CentOS 7 只有 Python 2.7 时，换源走内置兼容入口（`--engine py`），其余功能需要 Python 3.5+

## 目录

```
bin/ops                统一 CLI（唯一入口）
libsrc/                自研引擎源码（libexec 由构建复制过去，避免两处维护）
libexec/               本地化后的引擎（构建产物，带 MANIFEST.sha256）
vendor/                上游原始脚本 + 哈希清单（字节未改）
patches/localize.py    可审的本地化补丁表（显式替换 + 品牌残留断言）
etc/ops.conf           全局配置模板
tests/smoke.sh         冒烟测试（只读路径 + 安全门 + 参数校验 + JSON 结构 + 日志）
tests/single.sh        单文件冒烟（解包 / 菜单导航 / 0 返回 / 透传 / 缓存复用）
docs/USAGE.md          完整用法
build.sh               构建（校验上游 → 打补丁 → 语法自检）
pack.sh                打单文件 dist/ops.sh（自解包 + 交互菜单）
src/menu.sh            交互菜单源码（被 pack.sh 拼进单文件）
dist/ops.sh            单文件产物（生成物）
install.sh/uninstall.sh 全局安装 / 卸载
```

## 与其他方案的区别

上游页面是"复制一行 curl | bash 执行"，一次只能干一件事、每次都从网上下载。这里：

1. **默认不动系统**——改机必须 `--apply`，`--dry-run` 优先级最高，只读命令带 `--apply` 直接报错退出。
2. **离线自洽**——引擎随包安装，不再每次 curl 远端脚本。
3. **全程留痕**——每次执行追加到 `/var/log/xiajiu-ops/ops-YYYYMMDD.log`（含操作者、目录、参数）。
4. **可复盘**——上游原件留在 `vendor/`，构建时校验哈希；补丁是显式表，上游改版会直接构建失败而不是静默套用。

## IP 质量 / VPS 评测（V1.0 起内置）

```bash
ops vps                       # 硬件速测：CPU 单核/多核、内存、磁盘、下载（约 20 秒）
ops vps --full                # 先硬件速测，再跑一遍 IP 质量 / 网络体检
ops vps --json --out a.json   # 机器可读 + 落盘
ops ipq                       # IP 质量体检：风险评分 / IP 类型 / 邮件端口 / 解锁
ops netq                      # 网络体检：BGP / 三网延迟 / 回程路由 / 测速
ops netq -4 -L                # 只测 IPv4；低数据模式（跳过测速）
ops netq -- -h                # 看上游全部参数
```

- `ipq` / `netq` 分别来自 [IPQuality](https://github.com/xykt/IPQuality) 与 [NetQuality](https://github.com/xykt/NetQuality)（均 AGPL-3.0），已做本地化：关闭广告拉取、关闭 hit 计数器、去掉远端管道安装、交互菜单改本地重跑；**默认 `-n -p`**：不自动装依赖、不上传结果、不生成报告链接。
- `vps` 是本工具箱自研（不引入带自动更新 / 埋点 / 无提示装包的上游综合脚本），只读测量、临时文件结束即删；缺 `fio` 用 `dd` 兜底，缺工具就写「未测」。
- 两个命令都是只读，带 `--apply` 会直接报错退出。

## 第三方组件

本仓库不包含任何第三方源码：构建前由 `fetch-upstream.sh` 按固定 sha256 从上游获取。上游许可、修改范围与使用限制见 [THIRD_PARTY_NOTICE.md](THIRD_PARTY_NOTICE.md)。

## 注意

- `Permission denied` 时用 `bash bin/ops …`，或 `chmod +x bin/ops build.sh install.sh uninstall.sh`（从非 Linux 文件系统拷贝过来会丢执行位）。
- 只面向 Linux 服务器；非 Linux 直接报错退出。
- 扩容、换源、写 fstab 前请先做快照。工具会自己备份配置，但**不替你备份数据**。
- 容器环境（`systemd-detect-virt --container`）只允许检测，拒绝修改——这是上游的安全策略，保留未改。
