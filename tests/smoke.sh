#!/usr/bin/env bash
# 筱玖运维助手 冒烟测试：只跑只读路径 + 断言"改机命令被正确挡住"
# 用法：bash tests/smoke.sh            （默认跳过联网探测）
#      OPS_TEST_NET=1 bash tests/smoke.sh  （额外跑换源只读探测）
set -uo pipefail

cd -- "$(dirname -- "$0")/.."
OPS=./bin/ops
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); printf 'ok   %s\n' "$*"; }
no()   { FAIL=$((FAIL+1)); printf 'FAIL %s\n' "$*"; }
skip() { SKIP=$((SKIP+1)); printf 'skip %s\n' "$*"; }

# expect_rc <期望退出码> <说明> -- <命令...>
expect_rc() {
  local want=$1 desc=$2; shift 3
  local out rc
  out=$("$@" 2>&1); rc=$?
  if [ "$rc" = "$want" ]; then ok "$desc (rc=$rc)"
  else no "$desc：期望 rc=$want 实际 rc=$rc"; printf '%s\n' "$out" | sed 's/^/     /' | head -8; fi
}
# expect_out <期望出现的文本> <说明> -- <命令...>
expect_out() {
  local needle=$1 desc=$2; shift 3
  local out rc
  out=$("$@" 2>&1); rc=$?
  if [ "$rc" = 0 ] && printf '%s' "$out" | grep -qF -- "$needle"; then ok "$desc"
  else no "$desc：未找到「$needle」(rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     /' | head -8; fi
}

echo "== 筱玖运维助手 冒烟测试 =="

expect_out '筱玖运维助手' 'version 输出产品名' -- $OPS version
expect_out 'ops doctor'  'help 列出巡检命令' -- $OPS help
expect_out '不格式化'    'help disk 说明扩容边界' -- $OPS help disk
expect_rc 0 'path 可读' -- $OPS path
expect_rc 0 'config show 可读' -- $OPS config show
expect_rc 0 'self-check 通过（哈希/权限/解释器）' -- $OPS self-check

expect_rc 0 'inspect 只读' -- $OPS inspect
expect_rc 0 'health 只读' -- $OPS health
expect_rc 0 'network 只读' -- $OPS network
expect_rc 0 'doctor 三合一' -- $OPS doctor

# 安全门：只读命令必须拒绝 --apply
for c in inspect health network doctor self-check path; do
  expect_rc 2 "$c 拒绝 --apply" -- $OPS "$c" --apply
done

# 参数校验
expect_rc 2 '未知命令被拒' -- $OPS no-such-command
expect_rc 2 '未知参数被拒' -- $OPS inspect --nonsense
expect_rc 2 'mount 缺 --device 被拒' -- $OPS mount
expect_rc 2 'restore 缺 --backup 被拒' -- $OPS restore
expect_rc 2 '非法镜像源被拒' -- $OPS mirror --source bogus
expect_rc 2 '非法 disk 动作被拒' -- $OPS disk frobnicate

# disk：只读检查（成功/明确失败都算正常，不能是崩溃）
out=$($OPS disk check 2>&1); rc=$?
if [ "$rc" -le 1 ] && printf '%s' "$out" | grep -qE '扩容|停止|检查'; then
  ok "disk check 只读可运行 (rc=$rc)"
else
  no "disk check 行为异常 (rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     /' | head -10
fi

# 新增引擎：vps / netq 同为只读，必须拒绝 --apply
expect_rc 2 'vps 拒绝 --apply' -- $OPS vps --apply
expect_rc 2 'netq 拒绝 --apply' -- $OPS netq --apply
expect_rc 2 'netq 非法参数被拒' -- $OPS netq --badflag
expect_rc 2 'ipq 拒绝 --apply' -- $OPS ipq --apply
expect_out 'ops ipq' 'ipq 帮助已本地化' -- $OPS ipq -- -h

# vps --json：必须能解析，且 CPU 至少有一个正数
vjson=$($OPS vps --size 32 --seconds 1 --no-net --json 2>&1)
if printf '%s' "$vjson" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["cpu"]["single_sha256_mibs"] > 0; assert d["cpu"]["multi_sha256_mibs"] > 0' 2>/dev/null; then
  ok 'vps --json 可解析、CPU 单核/多核均有数值'
else
  no 'vps --json 输出异常'; printf '%s\n' "$vjson" | head -6
fi

# netq 帮助必须已本地化（不再是 bash <(curl ...)）
expect_out 'ops netq' 'netq 帮助已本地化（显示 ops netq，不是 curl 命令）' -- $OPS netq -- -h

# --dry-run 必须压过显式 apply：disk apply 会被降级成只读检查
out=$($OPS disk apply --dry-run 2>&1); rc=$?
if printf '%s' "$out" | grep -q 'apply 已降级为只读检查'; then
  ok "dry-run 压过 apply（disk apply 被降级，rc=$rc）"
else
  no 'dry-run 未压住 disk apply'; printf '%s\n' "$out" | sed 's/^/     /' | head -8
fi
# 同一份命令不能出现"将要扩容"的确认横幅
if printf '%s' "$out" | grep -q '扩容会先做快照'; then
  no 'dry-run 仍进入了扩容分支'
else
  ok 'dry-run 未进入扩容分支'
fi

# 日志：有记录且带操作者标记
if [ -f /var/log/xiajiu-ops/ops-"$(date +%Y%m%d)".log ] || \
   [ -f "$HOME/.local/state/xiajiu-ops/log/ops-$(date +%Y%m%d).log" ]; then
  logf=/var/log/xiajiu-ops/ops-"$(date +%Y%m%d)".log
  [ -f "$logf" ] || logf="$HOME/.local/state/xiajiu-ops/log/ops-$(date +%Y%m%d)".log
  grep -q 'user=' "$logf" && ok "操作日志有记录（$logf）" || no '日志缺少 user= 标记'
else
  no '日志文件未生成'
fi

# 换源只读探测（联网，默认跳过）
if [ "${OPS_TEST_NET:-0}" = 1 ]; then
  out=$($OPS mirror --source tuna 2>&1); rc=$?
  if printf '%s' "$out" | grep -q '只读检测完成\|已规划'; then ok "换源只读探测 (rc=$rc)"
  else no "换源只读探测失败 (rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     /' | head -12; fi
else
  skip '换源只读探测（设 OPS_TEST_NET=1 开启）'
fi

echo
printf '结果：%d 通过 / %d 失败 / %d 跳过\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" = 0 ] || exit 1
