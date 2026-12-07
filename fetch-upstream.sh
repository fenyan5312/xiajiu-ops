#!/usr/bin/env bash
# 获取构建所需的上游脚本（本仓库不转发上游源码，只提供可校验的抓取）
set -euo pipefail
cd -- "$(dirname -- "$0")"
mkdir -p vendor

say() { printf '%s\n' "$*"; }
die() { printf '获取上游失败：%s\n' "$*" >&2; exit 1; }

LIST='
682ec2b5eeae42bc15230bccff4105f39c7dae11ba2ec772b6d28b3660f95d0b  zeyuyun-tools-1.3.0.sh  https://www.zeyuyun.com/plugins/addons/finance_ops_assistant/assets/scripts/zeyuyun-tools-1.3.0.sh
61d0e96bc28c9370791904e4f287b268a88dc2b416b97d34456d2ce83f1ec62a  mirror.sh  https://www.zeyuyun.com/plugins/addons/finance_ops_assistant/mirror.sh
b54d94885ce831cc1760a6f634aa49ef419495a1eb126abff2b98511aed8981e  zeyuyun-disk-grow-1.0.0.sh  https://www.zeyuyun.com/plugins/addons/finance_ops_assistant/assets/scripts/zeyuyun-disk-grow-1.0.0.sh
6c40fe1ae40d969255cb63075c94882733b82ba43831341eb1aadeea7b1fbfcd  NetQuality-net.sh  https://raw.githubusercontent.com/xykt/NetQuality/main/net.sh
5dd9e105cbf39bcbcf4143339ae9c2a6335a123690135097847e8b39b9c2a8ea  IPQuality-ip.sh  https://raw.githubusercontent.com/xykt/IPQuality/main/ip.sh
'

if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
  die '需要 curl 或 wget'
fi
command -v sha256sum >/dev/null 2>&1 || die '需要 sha256sum（coreutils）'

fetch_one() {
  local sha=$1 name=$2 url=$3 dest="vendor/$2" got
  if [ -f "$dest" ]; then
    got=$(sha256sum "$dest" | awk '{print $1}')
    if [ "$got" = "$sha" ]; then say "  已存在，校验通过：$name"; return 0; fi
    say "  已存在但校验不符，重新下载：$name"
  fi
  say "  下载 $name"
  rm -f "$dest.part"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 -o "$dest.part" "$url" || { rm -f "$dest.part"; return 1; }
  else
    wget -q --https-only --timeout=20 --tries=2 -O "$dest.part" "$url" || { rm -f "$dest.part"; return 1; }
  fi
  got=$(sha256sum "$dest.part" | awk '{print $1}')
  if [ "$got" != "$sha" ]; then
    printf '  校验失败：%s / 期望 %s / 实际 %s\n' "$name" "$sha" "$got" >&2
    rm -f "$dest.part"
    return 1
  fi
  mv -f "$dest.part" "$dest"
}

say '== 获取上游脚本 =='
: > vendor/MANIFEST.sha256
while read -r sha name url; do
  [ -n "$sha" ] || continue
  fetch_one "$sha" "$name" "$url" || die "$name（地址：$url）"
  printf '%s  %s\n' "$sha" "$name" >> vendor/MANIFEST.sha256
done < <(printf '%s\n' "$LIST")

say ''
say '完成。接下来： ./build.sh'
