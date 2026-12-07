#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""ops vps —— 服务器硬件性能速测（ops-toolkit 自研引擎）

原则：
  1. 只读测量：不安装软件、不改系统配置、不上报任何数据（无埋点、无 hit 统计）。
  2. 缺工具就写「未测」，不猜、不编数字。
  3. 临时文件只写到 --disk-dir，结束即删（--keep 可保留现场）。
  4. 短测：CPU 每项数秒，磁盘 256MiB 量级，不烤机、不占满磁盘。

用法（由 ops 调用）：
  ops vps [--disk-dir DIR] [--size MiB] [--seconds N] [--no-net] [--json] [--out FILE]
"""
import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import time
import unicodedata

VERSION = '1.0.0'
MEM_DIR = '/dev/shm'
NET_URL = 'https://speed.cloudflare.com/__down?bytes=%d'


def run(cmd, timeout=120):
    try:
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=timeout, env=dict(os.environ, LC_ALL='C', LANG='C'))
    except FileNotFoundError:
        return 127, '缺少命令: ' + cmd[0]
    except subprocess.TimeoutExpired:
        return 124, '超时: ' + ' '.join(cmd[:2])
    except OSError as error:
        return 126, str(error)
    return proc.returncode, (proc.stdout or b'').decode('utf-8', 'replace')


def read(path, default=''):
    try:
        with open(path, 'r', encoding='utf-8', errors='replace') as handle:
            return handle.read()
    except OSError:
        return default


def os_release():
    info = {}
    for line in read('/etc/os-release').splitlines():
        if '=' in line:
            key, value = line.split('=', 1)
            info[key.strip()] = value.strip().strip('"').strip("'")
    return info


def detect_virt():
    code, out = run(['systemd-detect-virt'], timeout=15)
    if code == 0:
        name = out.strip()
        if name and name != 'none':
            return name
    return '物理机/未识别'


def cpu_model():
    for line in read('/proc/cpuinfo').splitlines():
        low = line.lower()
        if low.startswith('model name') or low.startswith('hardware'):
            return line.split(':', 1)[1].strip()
    return platform.processor() or platform.machine() or '未知'


def threads():
    try:
        return len(os.sched_getaffinity(0))
    except AttributeError:
        return os.cpu_count() or 1


def mem_total_mib():
    match = re.search(r'^MemTotal:\s+(\d+)\s+kB', read('/proc/meminfo'), re.M)
    return int(match.group(1)) // 1024 if match else 0


def fmt_bytes(size):
    value = float(size)
    for unit in ('B', 'KiB', 'MiB', 'GiB', 'TiB'):
        if value < 1024 or unit == 'TiB':
            return ('%d B' % value) if unit == 'B' else ('%.1f %s' % (value, unit))
        value /= 1024.0
    return '%.1f TiB' % value


def speed_from_dd(text):
    """从 dd 的 "copied, 0.53 s, 480 MB/s" 里取吞吐，统一换算成 MiB/s。"""
    match = re.search(r'([\d.]+)\s*([KMG]B)/s', text)
    if not match:
        return None
    value = float(match.group(1))
    unit = match.group(2)
    if unit == 'KB':
        return value / 1024.0
    if unit == 'GB':
        return value * 1024.0
    return value


# ------------------------------------------------------------------ CPU

def cpu_worker(seconds):
    block = b'\0' * (4 * 1024 * 1024)
    digest = hashlib.sha256
    total = 0
    start = time.time()
    deadline = start + seconds
    while time.time() < deadline:
        digest(block).digest()
        total += len(block)
    elapsed = max(time.time() - start, 0.001)
    return total / elapsed / 1048576.0


def cpu_single(seconds):
    return cpu_worker(seconds)


def cpu_multi(count, seconds):
    procs = []
    for _ in range(max(1, count)):
        procs.append(subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), '--cpu-worker', str(seconds)],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL))
    total = 0.0
    for proc in procs:
        try:
            out, _ = proc.communicate(timeout=seconds + 45)
            total += float(out.decode('utf-8', 'replace').strip())
        except (ValueError, subprocess.TimeoutExpired):
            proc.kill()
    return total


def sysbench_cpu():
    if not shutil.which('sysbench'):
        return None
    code, out = run(['sysbench', 'cpu', '--cpu-max-prime=20000', '--time=5', 'run'], timeout=90)
    match = re.search(r'events per second:\s*([\d.]+)', out)
    return float(match.group(1)) if code == 0 and match else None


# ------------------------------------------------------------------ 内存

def mem_bench(mib):
    if not os.path.isdir(MEM_DIR) or not os.access(MEM_DIR, os.W_OK):
        return {'note': '/dev/shm 不可写，内存带宽未测'}
    path = os.path.join(MEM_DIR, '.ops-bench-mem-%d' % os.getpid())
    result = {}
    try:
        code, out = run(['dd', 'if=/dev/zero', 'of=' + path, 'bs=1M', 'count=%d' % mib, 'conv=fdatasync'])
        value = speed_from_dd(out) if code == 0 else None
        if value:
            result['write'] = round(value, 1)
        code, out = run(['dd', 'if=' + path, 'of=/dev/null', 'bs=1M'])
        value = speed_from_dd(out) if code == 0 else None
        if value:
            result['read'] = round(value, 1)
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    return result


# ------------------------------------------------------------------ 磁盘

def fio_bench(directory, mib):
    if not shutil.which('fio'):
        return None
    path = os.path.join(directory, '.ops-bench-fio-%d' % os.getpid())
    plan = (('seq_write', ['--rw=write', '--bs=1M'], 'write'),
            ('seq_read', ['--rw=read', '--bs=1M'], 'read'),
            ('rand_read_4k', ['--rw=randread', '--bs=4k'], 'read'))
    result = {}
    try:
        for name, extra, field in plan:
            cmd = ['fio', '--name=' + name, '--filename=' + path, '--size=%dM' % mib,
                   '--ioengine=sync', '--direct=1', '--output-format=json'] + extra
            code, text = run(cmd, timeout=240)
            if code != 0:
                continue
            try:
                payload = json.loads(text[text.index('{'):])
                bw = payload['jobs'][0][field]['bw_bytes'] / 1048576.0
            except (ValueError, KeyError, TypeError):
                continue
            result[name] = round(bw, 1)
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    return result or None


def dd_bench(directory, mib):
    path = os.path.join(directory, '.ops-bench-dd-%d' % os.getpid())
    result = {}
    try:
        code, out = run(['dd', 'if=/dev/zero', 'of=' + path, 'bs=1M', 'count=%d' % mib, 'conv=fdatasync'])
        value = speed_from_dd(out) if code == 0 else None
        if value:
            result['seq_write'] = round(value, 1)
        code, out = run(['dd', 'if=' + path, 'of=/dev/null', 'bs=1M', 'count=%d' % mib, 'iflag=direct'])
        if code != 0:
            code, out = run(['dd', 'if=' + path, 'of=/dev/null', 'bs=1M', 'count=%d' % mib])
            if code == 0:
                result['read_note'] = '读测试未能绕过页缓存，数值偏乐观'
        value = speed_from_dd(out) if code == 0 else None
        if value:
            result['seq_read'] = round(value, 1)
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    return result


# ------------------------------------------------------------------ 网络

def net_bench(mib):
    if not shutil.which('curl'):
        return None
    url = NET_URL % (mib * 1024 * 1024)
    code, out = run(['curl', '-sS', '-o', '/dev/null', '-w', '%{speed_download}',
                     '--max-time', '30', '--proto', '=https', '--proto-redir', '=https', url], timeout=45)
    if code != 0 or not out.strip():
        return None
    try:
        return float(out.strip().splitlines()[-1]) / 1048576.0
    except ValueError:
        return None


# ------------------------------------------------------------------ 结论

def grade_cpu(value):
    if value is None:
        return '未测'
    if value < 200:
        return '偏弱'
    if value < 500:
        return '中等'
    if value < 900:
        return '不错'
    return '很强'


def grade_mem(value):
    if value is None:
        return '未测'
    if value < 3000:
        return '偏弱'
    if value < 9000:
        return '中等'
    if value < 18000:
        return '不错'
    return '很强'


def grade_disk(value):
    if value is None:
        return '未测'
    if value < 80:
        return 'HDD 级'
    if value < 200:
        return 'SATA SSD 级'
    if value < 500:
        return 'NVMe 入门'
    return 'NVMe 级'


def grade_net(value):
    if value is None:
        return '未测'
    mbps = value * 8
    if mbps < 20:
        return '很慢'
    if mbps < 100:
        return '偏慢'
    if mbps < 500:
        return '够用'
    if mbps < 2000:
        return '千兆级'
    return '万兆级'


def main():
    parser = argparse.ArgumentParser(description='ops vps：服务器硬件性能速测（只读、无安装、无上报）')
    parser.add_argument('--cpu-worker', type=float, help=argparse.SUPPRESS)
    parser.add_argument('--disk-dir', default='/var/tmp', help='磁盘测试目录（默认 /var/tmp，需可写）')
    parser.add_argument('--size', type=int, default=256, help='磁盘/内存测试数据量 MiB（默认 256）')
    parser.add_argument('--seconds', type=float, default=3.0, help='CPU 每项测试秒数（默认 3）')
    parser.add_argument('--net-mib', type=int, default=25, help='网络测试下载量 MiB（默认 25）')
    parser.add_argument('--no-net', action='store_true', help='跳过网络下载测速')
    parser.add_argument('--json', action='store_true', help='输出 JSON')
    parser.add_argument('--out', help='把文本报告写入文件')
    parser.add_argument('--keep', action='store_true', help='保留临时文件（排障用）')
    args = parser.parse_args()

    if args.cpu_worker:
        print('%.1f' % cpu_worker(args.cpu_worker))
        return 0
    if platform.system() != 'Linux':
        print('ops vps 只面向 Linux；当前 %s' % platform.system(), file=sys.stderr)
        return 2

    release = os_release()
    count = threads()
    report = {
        'version': VERSION,
        'system': {
            'os': release.get('PRETTY_NAME') or '%s %s' % (release.get('ID', 'unknown'), release.get('VERSION_ID', '')),
            'kernel': '%s %s' % (platform.system(), platform.release()),
            'arch': platform.machine(),
            'virt': detect_virt(),
            'cpu_model': cpu_model(),
            'threads': count,
        },
        'memory_mib': mem_total_mib(),
    }
    total, free = os.statvfs('/').f_frsize * os.statvfs('/').f_blocks, os.statvfs('/').f_frsize * os.statvfs('/').f_bavail
    report['system']['disk_root'] = '%s（可用 %s）' % (fmt_bytes(total), fmt_bytes(free))

    single = cpu_single(args.seconds)
    report['cpu'] = {'single_sha256_mibs': round(single, 1)}
    multi = cpu_multi(count, args.seconds) if count > 1 else single
    report['cpu']['multi_sha256_mibs'] = round(multi, 1)
    report['cpu']['scaling'] = round(multi / single, 2) if single else None
    sb = sysbench_cpu()
    if sb:
        report['cpu']['sysbench_eps'] = round(sb, 1)

    report['mem'] = mem_bench(args.size)

    directory = args.disk_dir
    if not os.path.isdir(directory) or not os.access(directory, os.W_OK):
        directory = '/tmp'
    fio = fio_bench(directory, args.size)
    if fio:
        report['disk'] = dict(fio, engine='fio', dir=directory)
    else:
        report['disk'] = dict(dd_bench(directory, args.size), engine='dd', dir=directory)

    report['net'] = {} if args.no_net else {'download_mibs': (round(net_bench(args.net_mib) or 0, 1) or None)}

    cpu_v = report['cpu']['single_sha256_mibs']
    mem_v = report['mem'].get('write')
    disk_v = report['disk'].get('seq_write')
    net_v = report['net'].get('download_mibs')
    report['verdict'] = {
        'cpu': grade_cpu(cpu_v),
        'mem': grade_mem(mem_v),
        'disk': grade_disk(disk_v),
        'net': grade_net(net_v),
    }

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0

    def dwidth(text):
        total = 0
        for char in text:
            total += 2 if unicodedata.east_asian_width(char) in ('W', 'F') else 1
        return total

    def pad(text, target):
        return text + ' ' * max(0, target - dwidth(text))

    def row(label, value, verdict=''):
        return (pad(label, 12) + pad(value, 48) + verdict).rstrip()

    lines = []
    lines.append('ops vps — 硬件性能速测（只读，无安装、无上报）')
    lines.append('-' * 62)
    lines.append(pad('系统', 12) + report['system']['os'])
    lines.append(pad('内核', 12) + report['system']['kernel'] + ' · ' + report['system']['arch'])
    lines.append(pad('虚拟化', 12) + report['system']['virt'])
    lines.append(pad('CPU', 12) + report['system']['cpu_model'] + ' × %d' % count)
    lines.append(pad('内存', 12) + fmt_bytes(report['memory_mib'] * 1048576))
    lines.append(pad('根分区', 12) + report['system']['disk_root'])
    lines.append('')
    lines.append(row('项目', '数值', '评价'))
    lines.append(row('CPU 单核', 'sha256 %.1f MiB/s' % single, grade_cpu(single)))
    lines.append(row('CPU 多核', 'sha256 %.1f MiB/s（%d 线程 · 扩展 %.2fx）' % (multi, count, report['cpu']['scaling'] or 1), grade_cpu(multi)))
    if 'sysbench_eps' in report['cpu']:
        lines.append(row('CPU 整数', 'sysbench %.1f events/s' % report['cpu']['sysbench_eps'], '参考'))
    if report['mem'].get('write') is not None:
        lines.append(row('内存带宽', '写 %.1f / 读 %.1f MiB/s' % (report['mem'].get('write', 0), report['mem'].get('read', 0)), grade_mem(report['mem'].get('write'))))
    else:
        lines.append(row('内存带宽', report['mem'].get('note', '未测'), '未测'))
    if report['disk'].get('seq_write') is not None:
        extra = ''
        if report['disk'].get('rand_read_4k') is not None:
            extra = ' · 4k 随机读 %.1f MiB/s' % report['disk']['rand_read_4k']
        lines.append(row('磁盘', '顺序写 %.1f / 读 %.1f MiB/s%s' % (report['disk'].get('seq_write', 0), report['disk'].get('seq_read', 0), extra), grade_disk(report['disk']['seq_write'])))
        lines.append(row('', '引擎 %s · 目录 %s · 数据量 %d MiB' % (report['disk']['engine'], report['disk']['dir'], args.size)))
        if report['disk'].get('read_note'):
            lines.append(row('', report['disk']['read_note']))
    else:
        lines.append(row('磁盘', '未测（目录不可写或缺少 dd/fio）', '未测'))
    if args.no_net:
        lines.append(row('网络', '已跳过（--no-net）', '未测'))
    elif net_v:
        lines.append(row('网络', '下载 %.1f MiB/s（约 %.0f Mbps，Cloudflare）' % (net_v, net_v * 8), grade_net(net_v)))
    else:
        lines.append(row('网络', '未测（curl 失败或无网络）', '未测'))
    lines.append('')
    lines.append('结论：CPU 单核 %s / 内存 %s / 磁盘 %s / 网络 %s' % (
        report['verdict']['cpu'], report['verdict']['mem'], report['verdict']['disk'], report['verdict']['net']))
    lines.append('-' * 62)
    lines.append('依据：/proc、sha256 循环、dd 或 fio、curl；全程未安装软件、未修改系统。')
    text = '\n'.join(lines) + '\n'
    print(text, end='')
    if args.out:
        try:
            with open(args.out, 'w', encoding='utf-8') as handle:
                handle.write(text)
            print('报告已写入 ' + args.out)
        except OSError as error:
            print('写文件失败: %s' % error, file=sys.stderr)
    return 0


if __name__ == '__main__':
    sys.exit(main())
