#!/usr/bin/env bash
# 全局安装 筱玖运维助手：构建 -> 复制到 /opt/xiajiu-ops -> 建配置/日志/状态目录 -> 链接 ops 到 PATH
set -euo pipefail

cd -- "$(dirname -- "$0")"

PREFIX=/opt/xiajiu-ops
BIN_DIR=/usr/local/bin
USER_MODE=0
FORCE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)   [ $# -ge 2 ] || { echo '--prefix 需要目录' >&2; exit 2; }; PREFIX=$2; shift ;;
    --bin-dir)  [ $# -ge 2 ] || { echo '--bin-dir 需要目录' >&2; exit 2; }; BIN_DIR=$2; shift ;;
    --user)     USER_MODE=1 ;;
    --force)    FORCE=1 ;;
    -h|--help)
      cat <<'EOF'
用法：sudo ./install.sh [选项]
  --prefix <目录>   安装位置，默认 /opt/xiajiu-ops
  --bin-dir <目录>  ops 命令软链位置，默认 /usr/local/bin
  --user            装到当前用户（~/opt/xiajiu-ops + ~/.local/bin），不需要 root
  --force           目标已存在时覆盖（会先备份旧版本为 .bak-时间戳）

安装后：
  ops self-check    自检
  ops doctor        巡检
EOF
      exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$USER_MODE" = 1 ]; then
  PREFIX=${PREFIX_USER:-$HOME/opt/xiajiu-ops}
  BIN_DIR=${BIN_DIR_USER:-$HOME/.local/bin}
fi

say() { printf '%s\n' "$*"; }

[ "$(uname -s)" = Linux ] || { echo '本工具只面向 Linux 服务器' >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo '安装需要 python3（用于本地化构建与引擎运行）' >&2; exit 2; }

if [ "$USER_MODE" != 1 ] && [ "$(id -u)" != 0 ]; then
  echo '安装到系统目录需要 root；或者用 --user 装到当前用户。' >&2
  exit 2
fi

say "== 1/5 构建本地化引擎 =="
./build.sh

say "== 2/5 部署到 $PREFIX =="
if [ -e "$PREFIX" ]; then
  if [ "$FORCE" != 1 ]; then
    echo "$PREFIX 已存在；确认要覆盖请加 --force（旧版本会先改名备份）。" >&2
    exit 2
  fi
  backup="$PREFIX.bak-$(date +%Y%m%d%H%M%S)"
  mv -- "$PREFIX" "$backup"
  say "旧版本已备份：$backup"
fi
mkdir -p -- "$(dirname -- "$PREFIX")"
cp -a -- . "$PREFIX"
rm -rf -- "$PREFIX/libexec/.build" 2>/dev/null || true
chmod 0755 -- "$PREFIX/bin/ops" "$PREFIX/build.sh" "$PREFIX/install.sh" "$PREFIX/uninstall.sh"
chmod 0755 -- "$PREFIX"/libexec/*.sh

say "== 3/5 目录与配置 =="
mkdir -p -- /var/lib/xiajiu-ops /var/log/xiajiu-ops /etc/xiajiu-ops 2>/dev/null || \
  mkdir -p -- "$HOME/.local/state/xiajiu-ops" "$HOME/.local/share/xiajiu-ops" "$HOME/.config/xiajiu-ops"
if [ -d /etc/xiajiu-ops ]; then
  if [ ! -f /etc/xiajiu-ops/ops.conf ]; then
    cp -- "$PREFIX/etc/ops.conf" /etc/xiajiu-ops/ops.conf
    chmod 0644 -- /etc/xiajiu-ops/ops.conf
    say '已生成 /etc/xiajiu-ops/ops.conf（全局默认值）'
  else
    say '保留已有 /etc/xiajiu-ops/ops.conf'
  fi
fi

say "== 4/5 链接命令到 $BIN_DIR =="
mkdir -p -- "$BIN_DIR"
ln -sfn -- "$PREFIX/bin/ops" "$BIN_DIR/ops"
say "$BIN_DIR/ops -> $PREFIX/bin/ops"

say "== 5/5 验收 =="
if "$BIN_DIR/ops" self-check; then
  say ''
  say '安装完成。直接运行：ops help'
else
  echo '自检未通过，请查看上面的输出。' >&2
  exit 1
fi

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) say "提示：$BIN_DIR 不在 PATH 里，把下面一行加进 ~/.bashrc"; say "  export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac
