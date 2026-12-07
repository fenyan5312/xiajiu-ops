#!/usr/bin/env bash
# 把 筱玖运维助手 打成单文件 dist/ops.sh：自解包（tar.gz + base64）+ 二级数字菜单
set -eo pipefail
cd -- "$(dirname -- "$0")"

say() { printf '%s\n' "$*"; }
die() { printf '打包失败：%s\n' "$*" >&2; exit 1; }

[ -f VERSION ] || die '缺少 VERSION'
[ -f src/menu.sh ] || die '缺少 src/menu.sh'
VERSION=$(cat VERSION)

say "== 1/4 构建引擎 =="
./build.sh >/dev/null || die 'build.sh 失败'

say "== 2/4 打包运行时 =="
WORK=$(mktemp -d)
cleanup() { rm -rf -- "$WORK"; }
trap cleanup EXIT
mkdir -p "$WORK/tree"
cp -a bin libexec "$WORK/tree/"
mkdir -p "$WORK/tree/etc"
cp etc/ops.conf "$WORK/tree/etc/"
cp VERSION "$WORK/tree/"
find "$WORK/tree" -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
find "$WORK/tree" -name '*.pyc' -delete 2>/dev/null || true
tar czf "$WORK/payload.tgz" -C "$WORK/tree" .
SHA=$(sha256sum "$WORK/payload.tgz" | awk '{print $1}')
say "   payload $(wc -c < "$WORK/payload.tgz") 字节  sha256=$SHA"

say "== 3/4 生成 dist/ops.sh =="
mkdir -p dist
OUT=dist/ops.sh

{
cat <<'HEADER'
#!/usr/bin/env bash
# ops.sh —— 筱玖运维助手 单文件版（生成物，不要手改；改源码后重新 pack.sh）
# 用法：  ./ops.sh            进入二级数字菜单（1/2/3 选，0 返回上一级）
#        ./ops.sh <命令> ... 直接执行（如 help / vps / ipq / mirror）
#   OPS_CACHE_DIR 指定解包缓存目录；OPS_NO_MENU=1 强制非交互。
set -o pipefail
OPS_SH_VERSION="__OPS_SH_VERSION__"
OPS_PAYLOAD_SHA="__OPS_PAYLOAD_SHA__"
OPS_SELF="$BASH_SOURCE"
if command -v readlink >/dev/null 2>&1; then
  OPS_SELF=$(readlink -f -- "$OPS_SELF" 2>/dev/null || printf '%s' "$OPS_SELF")
fi

ops_cache_root() {
  if [ -n "$OPS_CACHE_DIR" ]; then printf '%s' "$OPS_CACHE_DIR"; return 0; fi
  if [ -n "$XDG_CACHE_HOME" ]; then printf '%s/xiajiu-ops' "$XDG_CACHE_HOME"; return 0; fi
  printf '%s/.cache/xiajiu-ops' "$HOME"
}

OPS_CACHE_ROOT=$(ops_cache_root)
OPS_ROOT="$OPS_CACHE_ROOT/$OPS_PAYLOAD_SHA"

ops_die() { printf 'ops: %s\n' "$*" >&2; exit 2; }

ops_extract() {
  if [ -x "$OPS_ROOT/bin/ops" ]; then printf '%s' "$OPS_ROOT"; return 0; fi
  local tmp tarball
  tmp="$OPS_ROOT.tmp.$$"
  rm -rf -- "$tmp"
  mkdir -p -- "$tmp" || ops_die "无法创建缓存目录：$tmp"
  tarball="$tmp/payload.b64"
  awk '/^__OPS_PAYLOAD_BEGIN__$/{f=1;next} /^__OPS_PAYLOAD_END__$/{f=0} f' "$OPS_SELF" > "$tarball" \
    || ops_die '读取自身载荷失败'
  [ -s "$tarball" ] || ops_die '载荷为空（文件被截断？）'
  base64 -d < "$tarball" > "$tmp/payload.tgz" 2>/dev/null || ops_die 'base64 解码失败'
  printf '%s  %s\n' "$OPS_PAYLOAD_SHA" "$tmp/payload.tgz" | sha256sum -c - >/dev/null 2>&1 \
    || ops_die '单文件内容校验失败（文件被改动或损坏）'
  tar xzf "$tmp/payload.tgz" -C "$tmp" || ops_die '解包失败（需要 tar/gzip）'
  rm -f "$tarball" "$tmp/payload.tgz"
  mkdir -p -- "$OPS_CACHE_ROOT" || ops_die "无法创建 $OPS_CACHE_ROOT"
  rm -rf -- "$OPS_ROOT"
  mv -- "$tmp" "$OPS_ROOT" || ops_die "写入缓存失败：$OPS_ROOT"
  printf '%s' "$OPS_ROOT"
}

ops_boot() {
  local root
  root=$(ops_extract) || exit 2
  OPS_ROOT=$root
  [ -x "$OPS_ROOT/bin/ops" ] || ops_die "引擎不可执行：$OPS_ROOT/bin/ops"
}

ARG1="$1"
case "$ARG1" in
  --version|-V|--ops-version)
    ops_boot
    printf '筱玖运维助手 V%s（单文件版）\n' "$OPS_SH_VERSION"
    printf '解包缓存 %s\n' "$OPS_ROOT"
    exit 0 ;;
  menu|--menu)
    shift || true ;;
  "")
    : ;;
  *)
    ops_boot
    exec "$OPS_ROOT/bin/ops" "$@" ;;
esac

ops_boot
HEADER
cat src/menu.sh
cat <<'FOOTER'

if [ "$OPS_MENU_FORCE" = 1 ]; then
  menu_main
  exit 0
fi
if [ "$OPS_NO_MENU" = 1 ] || [ ! -t 0 ] || [ ! -t 1 ]; then
  printf '当前不是交互终端。直接用命令形式，例如：\n' >&2
  printf '  %s help\n  %s vps\n  %s ipq\n  %s self-check\n' "$0" "$0" "$0" "$0" >&2
  exit 2
fi
menu_main
exit 0
FOOTER
printf '__OPS_PAYLOAD_BEGIN__\n'
base64 "$WORK/payload.tgz"
printf '__OPS_PAYLOAD_END__\n'
} > "$OUT"

sed -i "s/__OPS_SH_VERSION__/$VERSION/g; s/__OPS_PAYLOAD_SHA__/$SHA/g" "$OUT"
chmod 0755 "$OUT"

say "== 4/4 自检 =="
bash -n "$OUT" || die '生成物 bash 语法错误'
"$OUT" --version || die '生成物无法启动'
say "   产物：$OUT  （$(wc -c < "$OUT") 字节）"
say ''
say '用法：'
say '  ./dist/ops.sh            交互菜单（1/2/3 选，0 返回上一级）'
say '  ./dist/ops.sh vps        直接跑子命令'
say '  sudo ./dist/ops.sh       以 root 进菜单（改机项才可用）'
