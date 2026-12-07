#!/usr/bin/env bash
# 卸载 筱玖运维助手：只删软链和程序目录，数据目录默认保留（--purge 才删）
set -euo pipefail

PREFIX=/opt/xiajiu-ops
BIN_DIR=/usr/local/bin
PURGE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)  PREFIX=$2; shift ;;
    --bin-dir) BIN_DIR=$2; shift ;;
    --purge)   PURGE=1 ;;
    -h|--help) echo '用法：sudo ./uninstall.sh [--prefix 目录] [--bin-dir 目录] [--purge]'; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
  shift
done

say() { printf '%s\n' "$*"; }

if [ -L "$BIN_DIR/ops" ]; then
  rm -f -- "$BIN_DIR/ops"; say "已移除 $BIN_DIR/ops"
elif [ -e "$BIN_DIR/ops" ]; then
  say "$BIN_DIR/ops 不是本工具的软链，跳过（请手动确认）"
fi

if [ -d "$PREFIX" ]; then
  rm -rf -- "$PREFIX"; say "已删除程序目录 $PREFIX"
fi

if [ "$PURGE" = 1 ]; then
  say ''
  say '准备删除数据目录（备份、扩容记录、日志都会消失）：'
  say "  /var/lib/xiajiu-ops  /var/log/xiajiu-ops  /etc/xiajiu-ops"
  printf '确认删除请输入 YES PURGE：'
  read -r answer
  if [ "$answer" = 'YES PURGE' ]; then
    rm -rf -- /var/lib/xiajiu-ops /var/log/xiajiu-ops /etc/xiajiu-ops
    say '已删除数据目录。'
  else
    say '确认不匹配，数据目录保留。'
  fi
else
  say ''
  say '数据目录已保留：'
  say '  /var/lib/xiajiu-ops   配置备份、磁盘扩容记录'
  say '  /var/log/xiajiu-ops   操作日志'
  say '  /etc/xiajiu-ops       全局配置'
  say '需要一起删：./uninstall.sh --purge'
fi
