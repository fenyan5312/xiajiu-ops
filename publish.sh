#!/usr/bin/env bash
# 把当前源码树同步到公开仓库并推送（只同步允许公开的文件）
# 用法： ./publish.sh <本地 clone 路径> [提交信息]
set -euo pipefail
cd -- "$(dirname -- "$0")"

TARGET=${1:-"$HOME/alma/xiajiu-ops"}
MSG=${2:-"chore: 同步发布"}
[ -d "$TARGET/.git" ] || { echo "不是 git 仓库：$TARGET" >&2; exit 2; }

FILES="bin src patches libsrc tests docs etc build.sh pack.sh install.sh uninstall.sh README.md NOTICE.md THIRD_PARTY_NOTICE.md VERSION .gitignore .gitattributes fetch-upstream.sh"
for item in $FILES; do
  if [ -e "$item" ]; then
    rm -rf -- "$TARGET/$item"
    cp -a -- "$item" "$TARGET/$item"
  fi
done

cd -- "$TARGET"
git add -A
if git diff --cached --quiet; then
  echo '没有变化，跳过提交。'
  exit 0
fi
git commit -q -m "$MSG"
if ! git push -q origin HEAD 2>/dev/null; then
  echo '推送失败。' >&2
  echo '  - 在 Windows 侧执行（或在 Git Bash 里跑）：本脚本会使用系统凭据' >&2
  echo '  - 在 WSL 里：先 gh auth setup-git 或配置 credential.helper，否则没有凭据' >&2
  exit 1
fi
echo "已推送：$(git remote get-url origin)  $(git log --oneline -1)"
