#!/usr/bin/env bash
# ops.sh 交互菜单（由 pack.sh 打进单文件；运行时不依赖仓库）
# 约定：一级菜单选分类，二级菜单选动作；任何一级输入 0 = 返回上一级。

OPS_MENU_PAUSE=1

menu_say() { printf '%s\n' "$*"; }

# 只在真终端清屏；管道/重定向时不动，方便日志与自动化
menu_screen() { if [ -t 1 ]; then printf '\033[H\033[2J'; fi; }

menu_hit_enter() {
  [ "$OPS_MENU_PAUSE" = 1 ] || return 0
  printf '\n按回车返回菜单...'
  IFS= read -r _ || true
}

menu_bad() {
  local got=$1
  [ -n "$got" ] || got='空'
  printf '无效输入：%s（请输入菜单里的编号，0 返回上一级）\n' "$got"
  sleep 1
}

menu_run() {
  "$OPS_ROOT/bin/ops" "$@"
  local rc=$?
  menu_hit_enter
  return $rc
}

# 改机动作：先只读预演 -> 输入 y -> 再执行（--yes 只免引擎二次确认，校验全保留）
menu_confirm() {
  local title=$1
  shift
  menu_say "—— $title ——"
  "$OPS_ROOT/bin/ops" "$@" || true
  menu_say ''
  printf '确认执行修改？输入 y 回车执行，直接回车取消：'
  local ans=''
  IFS= read -r ans || true
  case "$ans" in
    y|Y|yes|YES) ;;
    *) menu_say '已取消，未修改系统。'; menu_hit_enter; return 0 ;;
  esac
  "$OPS_ROOT/bin/ops" "$@" --apply --yes
  menu_hit_enter
}

menu_prompt() {
  printf '%s' "$1"
  local value=''
  IFS= read -r value || true
  printf '%s' "$value"
}

menu_inspect() {
  while :; do
    menu_screen
    printf '\n--- 巡检 · 看现状 ---\n'
    printf ' 1) 一键巡检（系统 + 运行 + 网络）\n'
    printf ' 2) 系统概览（发行版/磁盘/时间）\n'
    printf ' 3) 运行状态（负载/内存/磁盘/inode/失败服务）\n'
    printf ' 4) 网络与端口（地址/路由/监听/DNS）\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run doctor ;;
      2) menu_run inspect ;;
      3) menu_run health ;;
      4) menu_run network ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_ip() {
  while :; do
    menu_screen
    printf '\n--- 网络与 IP 质量 ---\n'
    printf ' 1) IP 质量体检（风险评分/类型/流媒体与 AI 解锁）\n'
    printf ' 2) 网络体检（BGP/接入/三网延迟/回程路由/测速）\n'
    printf ' 3) 两个一起跑（IP 质量 → 网络体检）\n'
    printf ' 4) IP 质量 JSON 输出\n'
    printf ' 5) IP 质量体检并允许安装缺失依赖（会先提示）\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run ipq ;;
      2) menu_run netq ;;
      3) menu_run ipq; menu_run netq ;;
      4) menu_run ipq --json ;;
      5) menu_run ipq --install-deps ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_bench() {
  while :; do
    menu_screen
    printf '\n--- 硬件性能评测 ---\n'
    printf ' 1) 快速评测（CPU 3s/项 · 磁盘 256MiB · 下载 25MiB）\n'
    printf ' 2) 只看硬件，不测网络\n'
    printf ' 3) 完整评测（硬件 + IP 质量 + 网络体检）\n'
    printf ' 4) 自定义数据量\n'
    printf ' 5) JSON 输出\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run vps ;;
      2) menu_run vps --no-net ;;
      3) menu_run vps --full ;;
      4)
        local size seconds dir
        size=$(menu_prompt '磁盘/内存测试数据量 MiB（默认 256）：')
        seconds=$(menu_prompt 'CPU 每项测试秒数（默认 3）：')
        dir=$(menu_prompt '磁盘测试目录（默认 /var/tmp）：')
        [ -n "$size" ] || size=256
        [ -n "$seconds" ] || seconds=3
        [ -n "$dir" ] || dir=/var/tmp
        menu_run vps --size "$size" --seconds "$seconds" --disk-dir "$dir"
        ;;
      5) menu_run vps --json ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_mirror() {
  while :; do
    menu_screen
    printf '\n--- 软件源（改机需 root）---\n'
    printf ' 1) 检测与规划（只读）\n'
    printf ' 2) 换到阿里云源\n'
    printf ' 3) 换到清华源\n'
    printf ' 4) 换到中科大源\n'
    printf ' 5) 换回官方源\n'
    printf ' 6) 用 Python 引擎（Oracle Linux / CentOS 7 兼容）\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run mirror ;;
      2) menu_confirm '换源：阿里云（备份 → 原子写入 → 刷新校验 → 失败回滚）' mirror --source aliyun ;;
      3) menu_confirm '换源：清华' mirror --source tuna ;;
      4) menu_confirm '换源：中科大' mirror --source ustc ;;
      5) menu_confirm '换源：官方' mirror --source official ;;
      6) menu_confirm '换源：Python 引擎 + 清华源' mirror --source tuna --engine py ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_disk() {
  while :; do
    menu_screen
    printf '\n--- 磁盘与挂载 ---\n'
    printf ' 1) 扩容只读检查\n'
    printf ' 2) 扩容进度查看\n'
    printf ' 3) 执行扩容（先快照，不格式化）\n'
    printf ' 4) 挂载规划（需设备名）\n'
    printf ' 5) 执行挂载（写 fstab）\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1)
        local target
        target=$(menu_prompt '数据盘目录（默认 /www）：')
        [ -n "$target" ] || target=/www
        menu_run disk check --target "$target"
        ;;
      2)
        local target
        target=$(menu_prompt '数据盘目录（默认 /www）：')
        [ -n "$target" ] || target=/www
        menu_run disk status --target "$target"
        ;;
      3)
        local target
        target=$(menu_prompt '数据盘目录（默认 /www）：')
        [ -n "$target" ] || target=/www
        menu_confirm "扩容 $target（不格式化）" disk check --target "$target"
        ;;
      4)
        local dev
        dev=$(menu_prompt '设备名（如 /dev/vdb）：')
        if [ -z "$dev" ]; then menu_say '未输入设备名，取消。'; continue; fi
        menu_run mount --device "$dev"
        ;;
      5)
        local dev tdir
        dev=$(menu_prompt '设备名（如 /dev/vdb）：')
        if [ -z "$dev" ]; then menu_say '未输入设备名，取消。'; continue; fi
        tdir=$(menu_prompt '挂载目录（默认 /www）：')
        [ -n "$tdir" ] || tdir=/www
        menu_confirm "挂载 $dev -> $tdir" mount --device "$dev" --directory "$tdir"
        ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_time() {
  while :; do
    menu_screen
    printf '\n--- 时间同步 ---\n'
    printf ' 1) 查看时间/时区/NTP 状态（只读）\n'
    printf ' 2) 启用并校时（需 root）\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run time ;;
      2) menu_confirm '启用校时服务（启用已有 chrony/timesyncd）' time ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_toolbox() {
  while :; do
    menu_screen
    printf '\n--- 工具箱 ---\n'
    printf ' 1) 自检（引擎哈希/解释器/目录权限）\n'
    printf ' 2) 查看最近操作日志\n'
    printf ' 3) 配置查看\n'
    printf ' 4) 版本信息\n'
    printf ' 5) 安装到系统（复制本文件到 /usr/local/bin/ops）\n'
    printf ' 6) 清理解包缓存\n'
    printf ' 0) 返回上一级\n'
    printf '请输入编号（0 返回）：'
    local c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_run self-check ;;
      2) menu_run log -n 40 ;;
      3) menu_run config show ;;
      4) menu_run version ;;
      5) menu_install_system ;;
      6) menu_clear_cache ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}

menu_install_system() {
  local target=/usr/local/bin/ops
  menu_say "将把本单文件安装为：$target"
  if [ "$(id -u)" != 0 ]; then
    menu_say '需要 root；请用 sudo 运行本脚本后再选此项。'
    menu_hit_enter
    return 0
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    local backup="$target.bak-$(date +%Y%m%d%H%M%S)"
    mv -- "$target" "$backup" && menu_say "已备份旧文件：$backup"
  fi
  install -m 0755 -- "$OPS_SELF" "$target" && menu_say "安装完成：$target"
  menu_say '以后直接运行：ops（进入菜单） / ops vps（直接执行命令）'
  menu_hit_enter
}

menu_clear_cache() {
  menu_say "解包缓存：$OPS_CACHE_ROOT"
  printf '删除缓存（下次运行会重新解包）？输入 y 确认：'
  local ans=''
  IFS= read -r ans || true
  case "$ans" in
    y|Y) rm -rf -- "$OPS_CACHE_ROOT"; menu_say '已清理。' ;;
    *) menu_say '已取消。' ;;
  esac
  menu_hit_enter
}

menu_main() {
  OPS_MENU_PAUSE=1
  trap 'printf "\n"; exit 130' INT
  while :; do
    menu_screen
    local disk c
    disk=$(df -h / 2>/dev/null | awk 'NR==2{print $5" 已用 / "$2" 总"}')
    [ -n "$disk" ] || disk='未知'
    printf '\n'
    printf '============================================================\n'
    printf ' 筱玖运维助手   V%s\n' "$OPS_SH_VERSION"
    printf ' 主机 %s   用户 %s   时间 %s\n' "$(hostname 2>/dev/null)" "$(id -un 2>/dev/null)" "$(date '+%F %T')"
    printf ' 根分区 %s\n' "$disk"
    printf '============================================================\n'
    printf ' 1) 巡检 · 看现状\n'
    printf ' 2) 网络与 IP 质量\n'
    printf ' 3) 硬件性能评测\n'
    printf ' 4) 软件源\n'
    printf ' 5) 磁盘与挂载\n'
    printf ' 6) 时间同步\n'
    printf ' 7) 工具箱（自检/日志/安装）\n'
    printf ' 0) 退出\n'
    if [ "$(id -u)" != 0 ]; then
      printf ' 提示：当前不是 root，改机类操作会被拒绝。\n'
    fi
    printf '请输入编号（0 退出）：'
    c=''
    IFS= read -r c || return 0
    case "$c" in
      1) menu_inspect ;;
      2) menu_ip ;;
      3) menu_bench ;;
      4) menu_mirror ;;
      5) menu_disk ;;
      6) menu_time ;;
      7) menu_toolbox ;;
      0) return 0 ;;
      *) menu_bad "$c" ;;
    esac
  done
}
