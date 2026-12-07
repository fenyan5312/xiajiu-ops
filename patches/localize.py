#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""确定性的本地化构建：vendor/ 上游原始脚本  ->  libexec/ ops-toolkit 引擎。

三条硬规则（任何一条不满足就让构建失败，不产出半成品）：

1. 先校验 vendor/ 里上游文件的 sha256 与 vendor/MANIFEST.sha256 一致 —— 上游变了就必须先
   人工确认补丁表，防止"静默套用旧补丁"。
2. 只做显式替换（REPLACEMENTS 表）。每条替换若声明了期望次数，次数不符即失败。
3. 输出里不许再出现任何厂商品牌残留（zeyuyun / 泽御云 / ZeYuYun，大小写不敏感）——
   品牌只允许出现在 NOTICE.md 这类说明文件里，不允许留在可执行代码中。

替换只动"品牌、状态路径、临时文件名"，不碰任何安全校验、事务、回滚、探测逻辑。
"""

import hashlib
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
VENDOR = ROOT / 'vendor'
OUT = ROOT / 'libexec'

BRAND_RE = re.compile(r'zeyuyun|泽御云', re.IGNORECASE)

# 文件名映射：vendor 原名 -> libexec 交付名
FILES = {
    'zeyuyun-tools-1.3.0.sh':   'ops-tools.sh',        # 系统工具引擎（py3 主引擎 + py2.7 换源兼容入口）
    'mirror.sh':                'ops-mirror.sh',       # 软件源引擎 v2（bash 事务式换源）
    'zeyuyun-disk-grow-1.0.0.sh': 'ops-disk-grow.sh',  # 原数据盘扩容引擎
    'NetQuality-net.sh':        'ops-netq.sh',         # 网络质量体检引擎（AGPL-3.0）
    'IPQuality-ip.sh':          'ops-ipq.sh',          # IP 质量/风险/解锁引擎（AGPL-3.0）
}

# 每条规则：(原文, 新文, 期望次数或 None=至少 1 次)。次数不符 = 上游改版，构建失败。
TOOLS_RULES = [
    # heredoc 定界符改名（首尾同名，成对替换，不破坏结构）
    ("<<'ZEYUYUN_PY'", "<<'OPS_PY'", 1),
    ('\nZEYUYUN_PY\n', '\nOPS_PY\n', 1),
    ("<<'ZEYUYUN_LEGACY_PY'", "<<'OPS_LEGACY_PY'", 1),
    ('\nZEYUYUN_LEGACY_PY\n', '\nOPS_LEGACY_PY\n', 1),
    # 临时文件前缀 + 注释标记
    ("prefix='.zeyuyun-'", "prefix='.ops-toolkit-'", 2),
    ("prefix='zeyuyun-fstab-'", "prefix='ops-fstab-'", 1),
    ('# zeyuyun:', '# ops-toolkit:', 3),
    ("# Zeyuyun tools 1.3.0. Original implementation; never downloads/executes other scripts.",
     "# ops-toolkit tools engine 1.3.0 (localized build; upstream provenance in NOTICE.md).\n"
     "# Original implementation; never downloads/executes other scripts.", 1),
    ("STATE = '/var/lib/zeyuyun-tools'",
     "STATE = '/var/lib/ops-toolkit/tools'", 1),
    ("STATE = pathlib.Path('/var/lib/zeyuyun-tools')",
     "STATE = pathlib.Path('/var/lib/ops-toolkit/tools')", 1),
    # 结尾广告块 -> 版本横幅（原样匹配 4 行 print）
    ("    print('\\n========================================')\n"
     "    print('泽御云  zeyuyun.com')\n"
     "    print('稳定 · 安全 · 简单的云服务器服务')\n"
     "    print('========================================')",
     "    print('\\n----------------------------------------')\n"
     "    print('ops-toolkit 本地化构建 · 引擎 1.3.0')\n"
     "    print('----------------------------------------')", 1),
    ("description='泽御云服务器工具 1.3.0；自动识别系统，网页终端使用 --apply --yes 执行修改。'",
     "description='ops-toolkit 服务器工具 1.3.0；自动识别系统；修改类操作需 --apply，--yes 免交互确认。'", 1),
    ("print('泽御云工具 '+VERSION+'\\n'",
     "print('ops-toolkit '+VERSION+'\\n'", 1),
    # Python 2.7 兼容入口里的单行品牌横幅
    ("print('\\n泽御云  zeyuyun.com\\n稳定 · 安全 · 简单的云服务器服务')",
     "print('\\nops-toolkit 本地化构建 · 引擎 1.3.0')", 1),
    ("'Zeyuyun-Repository-Check/1.3.0'",
     "'ops-toolkit-Repository-Check/1.3.0'", 1),
    ("marker = 'https://zeyuyun.invalid/repo'",
     "marker = 'https://ops-toolkit.invalid/repo'", 1),
]

MIRROR_RULES = [
    # 引擎内部的 lib 分节标记 + 注释来源标记
    ('ZEYUYUN_NATIVE_', 'OPS_NATIVE_', None),
    ('# zeyuyun:', '# ops-toolkit:', 2),
    ("# ZeYuYun native mirror utility 2.0.0. This is our own engine, not a third-party launcher.",
     "# ops-toolkit mirror engine 2.0.0 (localized build; upstream provenance in NOTICE.md).\n"
     "# Original implementation: our own engine, not a third-party launcher.", 1),
    ("FOA_STATE_BASE='/var/lib/zeyuyun-mirrors'",
     "FOA_STATE_BASE='/var/lib/ops-toolkit/mirrors'", 1),
    ("FOA_LOCK_PATH='/run/zeyuyun-mirror.lock'",
     "FOA_LOCK_PATH='/run/ops-toolkit-mirror.lock'", 1),
    ("泽御云软件源工具 2.0.0", "ops-toolkit 软件源工具 2.0.0", 2),
    ("'泽御云 zeyuyun.com'", "'ops-toolkit 本地化构建'", 3),
    ('"ZeYuYun Mirror $FOA_VERSION_STRING"', '"ops-toolkit mirror $FOA_VERSION_STRING"', 1),
    ("# 泽御云：本机发行版原生软件源", "# ops-toolkit：本机发行版原生软件源", 1),
    ("# ZeYuYun mirror engine 2.0.0. Maintained independently by this plugin.",
     "# ops-toolkit mirror engine 2.0.0. Maintained independently by this plugin.", 1),
    ("# Original Zeyuyun APT planner.", "# Original ops-toolkit APT planner.", 1),
    ("# Zeyuyun native RPM repository planner.", "# ops-toolkit native RPM repository planner.", 1),
    ('/etc/yum.repos.d/zeyuyun-native.repo', '/etc/yum.repos.d/ops-native.repo', 1),
    ('.zeyuyun-mirror.XXXXXXXX', '.ops-mirror.XXXXXXXX', 1),
    ('*/zeyuyun-native.*', '*/ops-native.*', 1),
    ('${TMPDIR:-/tmp}/zeyuyun-native.XXXXXXXX', '${TMPDIR:-/tmp}/ops-native.XXXXXXXX', 1),
    ('candidate=zeyuyun-native.list', 'candidate=ops-native.list', 1),
    ('candidate="zeyuyun-native-$index.list"', 'candidate="ops-native-$index.list"', 1),
    ('files/zeyuyun-native.repo', 'files/ops-native.repo', 1),
]

GROW_RULES = [
    # heredoc 定界符改名
    ("<<'ZEYUYUN_POOL_PY'", "<<'OPS_POOL_PY'", 1),
    ('\nZEYUYUN_POOL_PY\n', '\nOPS_POOL_PY\n', 1),
    ("BASE = pathlib.Path('/var/lib/zeyuyun-disk-grow')",
     "BASE = pathlib.Path('/var/lib/ops-toolkit/disk-grow')", 1),
    ("print('泽御云  zeyuyun.com')", "print('ops-toolkit 本地化构建')", 1),
]

# NetQuality（AGPL-3.0）：只做三件事——写溯源、关广告、断远程自执行。
NETQ_RULES = [
    ('#!/bin/bash\nscript_version=',
     '#!/bin/bash\n# ops-toolkit localized build of NetQuality (upstream xykt/NetQuality, AGPL-3.0; see NOTICE.md)\nscript_version=', 1),
    # 广告位：上游会从 raw.githubusercontent 拉 ad*.ans 渲染横幅，本地化直接关闭
    ('show_ad(){\nRANDOM=$(date +%s)',
     'show_ad(){\nADLines=0; return 0  # ops-toolkit: 关闭上游广告拉取（不访问远端 ad 资源）\nRANDOM=$(date +%s)', 1),
    # 交互菜单：上游用 eval 拉取远端脚本重跑 -> 改成本地自调用
    ('eval "bash <(curl -sL https://Check.Place) -N"', 'exec bash "$0" -N', 1),
    ('eval "bash <(curl -sL https://Check.Place) -EN"', 'exec bash "$0" -EN', 1),
    # 文档里的自荐命令
    ('bash <(curl -sL https://Net.Check.Place)', 'ops netq', 3),
    ('bash <(curl -sL https://Check.Place)', 'ops netq', 2),
    # bash 版本过低时提示用户去跑远端升级脚本 -> 改成明确说明
    ('echo "bash <(curl -sL https://raw.githubusercontent.com/xykt/NetQuality/main/ref/upgrade_bash.sh)"',
     'echo "请先把 bash 升级到 4.3 以上再运行（本工具不会自动升级系统 bash）"', 1),
    # nexttrace 的管道安装：彻底去掉远程脚本执行，缺工具时明确提示
    ('curl -s nxtrace.org/nt|bash',
     'echo "跳过 nexttrace 自动安装：ops-toolkit 不执行远端管道脚本；需要路由测试请自行安装 nexttrace"', 1),
    # 同一处安装提示文案里的管道写法（纯字符串，不放行）
    ('curl nxtrace.org/nt |bash', 'nexttrace 官方安装器（本工具不自动执行）', 1),
    # 上游 hit 计数器：每跑一次统计一次，本地化关掉（不外联统计）
    ('local RunTimes=$(curl $CurlARG -s --max-time 10 "https://hits.xykt.de/net?action=hit" 2>&1)',
     "local RunTimes=''  # ops-toolkit: 关闭上游 hit 计数器（不外联统计）", 1),
    ('stail[stoday]="今日网络检测量："', 'stail[stoday]=""', 1),
    ('stail[stotal]="；总检测量："', 'stail[stotal]=""', 1),
    ('stail[thanks]="。感谢使用xy系列脚本！"', 'stail[thanks]=""', 1),
]

IPQ_RULES = [
    ('#!/bin/bash\nscript_version=',
     '#!/bin/bash\n# ops-toolkit localized build of IPQuality (upstream xykt/IPQuality, AGPL-3.0; see NOTICE.md)\nscript_version=', 1),
    ('show_ad(){\nRANDOM=$(date +%s)',
     'show_ad(){\nADLines=0; return 0  # ops-toolkit: 关闭上游广告拉取（不访问远端 ad 资源）\nRANDOM=$(date +%s)', 1),
    ('local RunTimes=$(curl $CurlARG -s --max-time 10 "https://hits.xykt.de/ip?action=hit" 2>&1)',
     "local RunTimes=''  # ops-toolkit: 关闭上游 hit 计数器（不外联统计）", 1),
    ('stail[stoday]="今日IP检测量："', 'stail[stoday]=""', 1),
    ('stail[stotal]="；总检测量："', 'stail[stotal]=""', 1),
    ('stail[thanks]="。感谢使用xy系列脚本！"', 'stail[thanks]=""', 1),
    ('bash <(curl -sL https://IP.Check.Place)', 'ops ipq', 3),
    ('bash <(curl -sL https://Check.Place)', 'ops ipq', 2),
    ('echo "bash <(curl -sL https://raw.githubusercontent.com/xykt/IPQuality/main/ref/upgrade_bash.sh)"',
     'echo "请先把 bash 升级到 4.0 以上再运行（本工具不会自动升级系统 bash）"', 1),
]

RULES = {
    'ops-tools.sh': TOOLS_RULES,
    'ops-mirror.sh': MIRROR_RULES,
    'ops-disk-grow.sh': GROW_RULES,
    'ops-netq.sh': NETQ_RULES,
    'ops-ipq.sh': IPQ_RULES,
}

PY_BLOCK_RE = re.compile(r"<<'(?P<tag>[A-Z_]+)'\n(?P<body>.*?)\n(?P=tag)\n", re.DOTALL)



def sha256(data):
    return hashlib.sha256(data).hexdigest()


def verify_vendor():
    manifest = VENDOR / 'MANIFEST.sha256'
    if not manifest.exists():
        sys.exit('缺少 vendor/MANIFEST.sha256：vendor 目录不完整，拒绝构建')
    expected = {}
    for line in manifest.read_text(encoding='utf-8').splitlines():
        if not line.strip() or line.startswith('#'):
            continue
        digest, name = line.split(None, 1)
        expected[name.strip()] = digest.lower()
    problems = []
    for name, digest in expected.items():
        path = VENDOR / name
        if not path.exists():
            problems.append('缺少上游文件: ' + name)
            continue
        actual = sha256(path.read_bytes())
        if actual != digest:
            problems.append('校验失败: {} 期望 {} 实际 {}'.format(name, digest, actual))
    if problems:
        sys.exit('vendor 校验失败，停止构建（上游变更需人工确认补丁表）：\n  ' + '\n  '.join(problems))
    print('[1/4] vendor 校验通过：{} 个上游文件'.format(len(expected)))


def apply_rules(text, name, rules):
    total = 0
    for old, new, count in rules:
        found = text.count(old)
        if count is None:
            if found < 1:
                sys.exit('补丁失配（{}）：未找到 {!r}，上游可能已改版'.format(name, old[:70]))
        else:
            if found != count:
                sys.exit('补丁失配（{}）：{!r} 期望 {} 次实际 {} 次'.format(name, old[:70], count, found))
        if new is None:
            continue
        text = text.replace(old, new)
        total += found
    left = BRAND_RE.findall(text)
    if left:
        lines = text.splitlines()
        hits = [i for i, line in enumerate(lines, 1) if BRAND_RE.search(line)]
        detail = '\n'.join('  第{}行: {}'.format(i, lines[i - 1].strip()[:160]) for i in hits[:20])
        raise SystemExit('品牌残留（{}）：{}\n{}'.format(name, sorted(set(left)), detail))
    return text, total


def check_python_blocks(name, text):
    checked = 0
    for match in PY_BLOCK_RE.finditer(text):
        tag = match.group('tag')
        if tag.endswith('LEGACY_PY'):
            continue  # Python 2.7 兼容块，由 py3 无法编译，跳过
        body = match.group('body')
        try:
            compile(body, '{}:{}'.format(name, tag), 'exec')
        except SyntaxError as error:
            sys.exit('内嵌 Python 语法错误（{}:{}）：{}'.format(name, tag, error))
        checked += 1
    return checked


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    verify_vendor()
    out_lines = []
    for src_name, dst_name in FILES.items():
        src = VENDOR / src_name
        if not src.exists():
            sys.exit('缺少上游文件: ' + str(src))
        text = src.read_text(encoding='utf-8')
        text, count = apply_rules(text, dst_name, RULES[dst_name])
        blocks = check_python_blocks(dst_name, text)
        dst = OUT / dst_name
        dst.write_text(text, encoding='utf-8', newline='\n')
        dst.chmod(0o755)
        out_lines.append('{}  {}'.format(sha256(dst.read_bytes()), dst_name))
        print('[2/4] {} <- {}：应用 {} 处替换，校验 {} 段内嵌 Python'.format(
            dst_name, src_name, count, blocks))
    (OUT / 'MANIFEST.sha256').write_text('\n'.join(out_lines) + '\n', encoding='utf-8')
    print('[3/4] 已写入 libexec/MANIFEST.sha256')
    print('[4/4] 本地化构建完成（品牌残留 0，安全逻辑未改动）')
    return 0


if __name__ == '__main__':
    sys.exit(main())
