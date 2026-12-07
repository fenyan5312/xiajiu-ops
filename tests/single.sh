#!/usr/bin/env bash
# 单文件版 dist/ops.sh 冒烟：解包、菜单导航、0 返回、命令透传
set -uo pipefail
cd -- "$(dirname -- "$0")/.."

SH=dist/ops.sh
[ -x "$SH" ] || { echo '缺少 dist/ops.sh，先跑 ./pack.sh'; exit 2; }

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf 'ok   %s\n' "$*"; }
bad() { FAIL=$((FAIL+1)); printf 'FAIL %s\n' "$*"; }

# 1 版本 + 解包
out=$("$SH" --version 2>&1)
printf '%s' "$out" | grep -q '单文件版' && ok '--version 可运行（自解包成功）' || { bad '--version 失败'; printf '%s\n' "$out" | head -5; }

# 2 非交互、无参数：应明确提示并 rc=2
out=$("$SH" < /dev/null 2>&1); rc=$?
if [ "$rc" = 2 ] && printf '%s' "$out" | grep -q '不是交互终端'; then ok "非交互无参数被正确拒绝 (rc=$rc)"
else bad "非交互行为异常 (rc=$rc)"; printf '%s\n' "$out" | head -5; fi

# 3 菜单：主菜单 → 巡检 → 0 返回 → 0 退出
out=$(printf '1\n0\n0\n' | OPS_MENU_FORCE=1 "$SH" 2>&1)
if printf '%s' "$out" | grep -q '筱玖运维助手' && printf '%s' "$out" | grep -q '巡检 · 看现状'; then
  ok '一级菜单与二级菜单都能渲染'
else bad '菜单渲染异常'; printf '%s\n' "$out" | head -20; fi
if printf '%s' "$out" | grep -q '请输入编号（0 返回）：'; then ok '二级菜单有 0 返回提示'
else bad '二级菜单缺少 0 返回提示'; fi

# 4 工具箱 → 版本信息（真实执行 + 暂停 + 返回）
out=$(printf '7\n4\n\n0\n0\n' | OPS_MENU_FORCE=1 "$SH" 2>&1)
printf '%s' "$out" | grep -q '筱玖运维助手 V1\.' && ok '菜单能真实执行子命令（版本信息）' \
  || { bad '菜单执行子命令失败'; printf '%s\n' "$out" | tail -20; }

# 5 非法输入不崩
out=$(printf '9\n0\n' | OPS_MENU_FORCE=1 "$SH" 2>&1)
printf '%s' "$out" | grep -q '无效输入' && ok '非法输入有提示且不退出菜单' || bad '非法输入处理异常'

# 6 命令透传
out=$("$SH" vps --size 32 --seconds 1 --no-net 2>&1)
printf '%s' "$out" | grep -q '硬件性能速测' && ok '带参数直接透传（vps）' || { bad '透传失败'; printf '%s\n' "$out" | head -8; }

# 7 缓存复用：第二次启动应命中缓存
cache=$(OPS_CACHE_DIR=$(mktemp -d) "$SH" --version 2>&1 | sed -n 's/^解包缓存 //p')
if [ -n "$cache" ] && [ -x "$cache/bin/ops" ]; then ok "解包缓存就绪：$cache"
else bad '解包缓存未生成'; fi
before=$(stat -c %Y "$cache" 2>/dev/null)
sleep 1
OPS_CACHE_DIR=$(dirname -- "$cache") "$SH" --version >/dev/null 2>&1
after=$(stat -c %Y "$cache" 2>/dev/null)
[ "$before" = "$after" ] && ok '第二次启动复用缓存（未重新解包）' || bad '缓存被重复解包'

printf '\n结果：%d 通过 / %d 失败\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ] || exit 1
