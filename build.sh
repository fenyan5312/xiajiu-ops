#!/usr/bin/env bash
# 构建 筱玖运维助手：vendor(上游原始) -> libexec(本地化引擎) -> 校验 -> 交付
# 只做三件事：校验上游哈希、套用显式补丁、做语法自检。任何一步失败即退出，不产出半成品。
set -euo pipefail

cd -- "$(dirname -- "$0")"

say() { printf '%s\n' "$*"; }
die() { printf '构建失败：%s\n' "$*" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || die '需要 python3 执行本地化补丁'
[ -f VERSION ] || die '缺少 VERSION'

say "== 筱玖运维助手 $(cat VERSION) 本地化构建 =="

# 0) vendor 不在仓库里（公开版）：先按固定 sha256 抓上游
if [ ! -f vendor/MANIFEST.sha256 ] || [ ! -f vendor/zeyuyun-tools-1.3.0.sh ]; then
  [ -x ./fetch-upstream.sh ] || die '缺少 fetch-upstream.sh，无法获取上游脚本'
  say '[fetch] vendor 缺失，先获取上游（需要联网）'
  ./fetch-upstream.sh || die '获取上游失败'
fi

# 1) 上游哈希校验 + 套用补丁 + 内嵌 Python 语法检查（全部在 localize.py 内完成）
python3 patches/localize.py || die 'localize.py 未通过'

# 1.5) 自研引擎直接搬运（libsrc -> libexec），并做 Python 语法自检
for src in libsrc/*.py; do
  [ -e "$src" ] || continue
  dst="libexec/$(basename "$src")"
  cp -- "$src" "$dst"
  chmod 0755 -- "$dst"
  python3 -m py_compile "$dst" || die "Python 语法错误：$dst"
  rm -rf -- "__pycache__" libexec/__pycache__ libsrc/__pycache__ 2>/dev/null || true
  say "[copy] $src -> $dst（已编译校验）"
done

# 2) shell 语法自检：bash -n 只解析不执行，heredoc 里的 Python 不会被当成 bash 执行
for f in libexec/*.sh; do
  bash -n "$f" || die "bash 语法错误：$f"
done
say '[check] bash -n 通过：'$(ls libexec/*.sh | wc -l)' 个 shell 引擎'

# 3) 交付前确认没有品牌残留、没有意外引用外部下载地址
if grep -rEil 'zeyuyun|泽御云' libexec/ >/dev/null 2>&1; then
  die 'libexec 仍存在品牌残留，拒绝交付'
fi
if grep -rn 'curl.*zeyuyun\|wget.*zeyuyun' libexec/ >/dev/null 2>&1; then
  die 'libexec 仍引用上游下载地址（本地化应完全离线自洽）'
fi
# 不允许任何引擎"拉远端脚本再执行"：这是本地化要杜绝的第一类风险
if grep -rnE '\|\s*bash|bash\s+<\(curl' libexec/ >/dev/null 2>&1; then
  echo '--- 命中行 ---' >&2
  grep -rnE '\|\s*bash|bash\s+<\(curl' libexec/ | head -10 >&2
  die 'libexec 仍存在"远端脚本管道执行"'
fi
say '[check] 品牌残留 0 / 外部下载引用 0 / 远端管道执行 0'

# 4) 记录交付清单，供 ops self-check 复核
( cd libexec && find . -maxdepth 1 -type f ! -name MANIFEST.sha256 -printf '%P\n' | sort | xargs sha256sum | tee MANIFEST.sha256 >/dev/null )
say '[check] libexec/MANIFEST.sha256 已生成'
say ''
say '构建完成。下一步：'
say '  ./bin/ops help            # 直接使用'
say '  sudo ./install.sh         # 装到全局（/opt/xiajiu-ops + /usr/local/bin/ops）'
