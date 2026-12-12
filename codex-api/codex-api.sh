#!/bin/sh
# 切换 Codex CLI 使用的 API。
# 配置放在同目录的 profiles.conf，每个启用的 [名称] 段写 url= 和 key=，其他行原样写入。
# 仓库中的 profiles.conf 只有模板，不包含真实地址或密钥；请在本机填写后再使用。
# 原理：修改 ~/.codex/config.toml 里 [model_providers.custom] 的
# base_url、experimental_bearer_token 等字段，重新打开 Codex 生效。
#
# 用法：
#   codex-api.sh            交互菜单选择
#   codex-api.sh <名称>      直接切换，如 codex-api.sh xingchi
#   codex-api.sh list       列出所有配置
#   codex-api.sh status     查看当前使用的配置
#   codex-api.sh toggle     按 profiles.conf 顺序切到下一个
set -eu

case "${1:-}" in
    -h|--help|help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
[ "$#" -le 1 ] || { echo '最多一个参数，见 codex-api.sh --help' >&2; exit 2; }

script_dir=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
if [ -z "${CODEX_API_PROFILES:-}" ]; then
    profile_home=${CODEX_API_PROFILES_HOME:-$HOME/.config/codex-api}
    if [ -f "$profile_home/profiles.conf" ]; then
        export CODEX_API_PROFILES="$profile_home/profiles.conf"
    else
        export CODEX_API_PROFILES="$script_dir/profiles.conf"
    fi
else
    export CODEX_API_PROFILES
fi

exec python3 - "${1:-}" <<'PY'
import json
import os
import re
import sys
import tempfile
from pathlib import Path

try:
    import tomllib
except ImportError:
    sys.exit('需要 Python 3.11 或更新版本。')

ALIASES = {'url': 'base_url', 'key': 'experimental_bearer_token'}


def load_profiles(path):
    """解析 profiles.conf，返回 {名称: {config.toml 字段: 值}}，保持顺序。"""
    profiles, cur = {}, None
    for n, raw in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        m = re.fullmatch(r'\[([^\]\s]+)\]', line)
        if m:
            cur = profiles.setdefault(m[1], {})
            continue
        if cur is None or '=' not in line:
            sys.exit(f'profiles.conf 第 {n} 行格式不对：{raw}')
        k, v = (s.strip() for s in line.split('=', 1))
        if len(v) >= 2 and v[0] == v[-1] and v[0] in '"\'':
            v = v[1:-1]
        cur[ALIASES.get(k, k)] = v
    active = {}
    for name, fields in profiles.items():
        present = {ALIASES[need] in fields for need in ('url', 'key')}
        if not any(present):
            # Empty sections in the checked-in template are intentional.
            continue
        if not all(present):
            sys.exit(f'配置 [{name}] 必须同时填写 url= 和 key=')
        for need in ('url', 'key'):
            if ALIASES[need] not in fields:
                sys.exit(f'配置 [{name}] 缺少 {need}=')
        active[name] = fields
    if not active:
        sys.exit('profiles.conf 里没有启用的配置；请在至少一个段中填写 url= 和 key=。')
    return active


def mask(v):
    return f'{v[:6]}...{v[-4:]}' if len(v) > 12 else v


def edit_section(original, values):
    """在 [model_providers.custom] 里设置/删除字符串字段，值为 None 表示删除。"""
    section = re.search(
        r'(?m)^[ \t]*\[model_providers\.custom\][ \t]*(?:#[^\r\n]*)?\r?\n'
        r'(?P<body>.*?)(?=^[ \t]*\[|\Z)',
        original, re.DOTALL)
    if section is None:
        sys.exit('找不到 [model_providers.custom] 配置段。')
    body = section['body']
    nl = '\r\n' if '\r\n' in original else '\n'
    for key, value in values.items():
        pattern = (rf'''(?m)^([ \t]*{re.escape(key)}[ \t]*=[ \t]*)'''
                   r'''(?:"(?:\\.|[^"\\\r\n])*"|'[^'\r\n]*')([ \t]*(?:#[^\r\n]*)?)(?=\r?$)''')
        if value is None:
            body, n = re.subn(pattern + r'(?:\r?\n|\Z)', '', body)
            continue
        body, n = re.subn(pattern, lambda m: m[1] + json.dumps(value) + m[2], body)
        if n == 0:  # 没有这一行就加在段末尾
            stripped = body.rstrip('\r\n')
            trailing = body[len(stripped):] or nl
            line = f'{key} = {json.dumps(value)}'
            body = (stripped + nl + line if stripped else line) + trailing
        elif n > 1:
            sys.exit(f'[model_providers.custom] 中有多行 {key}，请先手动处理。')
    return original[:section.start('body')] + body + original[section.end('body'):]


def write_atomic(path, text):
    mode = path.stat().st_mode & 0o777
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temp_path = Path(temp.name)
    try:
        temp_path.write_bytes(text.encode('utf-8'))
        os.chmod(temp_path, mode)
        temp_path.replace(path)
    finally:
        temp_path.unlink(missing_ok=True)


def choose(names, current):
    print(f"当前：{current or '不在 profiles.conf 中'}\n")
    for i, name in enumerate(names, 1):
        mark = '*' if name == current else ' '
        print(f"{mark} {i}) {name:<12} {profiles[name]['base_url']}")
    try:
        with open('/dev/tty') as tty:
            print('\n选择编号 (回车取消): ', end='', flush=True)
            choice = tty.readline().strip()
    except OSError:
        sys.exit('没有终端，无法显示菜单，请直接指定名称。')
    if not choice:
        sys.exit(0)
    if not (choice.isdigit() and 1 <= int(choice) <= len(names)):
        sys.exit('无效选择')
    return names[int(choice) - 1]


profiles_path = Path(os.environ['CODEX_API_PROFILES'])
if not profiles_path.is_file():
    sys.exit(f'找不到配置文件：{profiles_path}')
codex_dir = Path(os.environ.get('CODEX_HOME') or Path.home() / '.codex').expanduser()
config_file = (codex_dir / 'config.toml').resolve()

DEFAULT_CONFIG = '''model_provider = "custom"
model = "gpt-6.1-sol"
model_reasoning_effort = "high"
model_catalog_json = "/data/data/com.termux/files/home/.codex/models.reasoning-high.json"

[model_providers.custom]
name = "custom"
wire_api = "responses"
requires_openai_auth = false
base_url = ""
experimental_bearer_token = ""
'''

if not config_file.exists():
    codex_dir.mkdir(parents=True, exist_ok=True)
    config_file.write_text(DEFAULT_CONFIG, encoding='utf-8')
    os.chmod(config_file, 0o600)
    print(f'已创建默认 Codex 配置：{config_file}')

profiles = load_profiles(profiles_path)
names = list(profiles)
action = sys.argv[1]

try:
    original = config_file.read_bytes().decode('utf-8')
    config = tomllib.loads(original)
    if config.get('model_provider') != 'custom':
        sys.exit('当前 Codex 未选中 custom（model_provider = "custom"），无法切换。')
    provider = config.get('model_providers', {}).get('custom', {})
    url_now, key_now = provider.get('base_url'), provider.get('experimental_bearer_token')
    current = (next((n for n, p in profiles.items()
                     if p['base_url'] == url_now and p['experimental_bearer_token'] == key_now), None)
               or next((n for n, p in profiles.items() if p['base_url'] == url_now), None))

    if action in ('status', 'current'):
        print(f"当前 API：{current or '不在 profiles.conf 中'}（{url_now}）")
        sys.exit(0)
    if action == 'list':
        for n in names:
            print(f"{'*' if n == current else ' '} {n:<12} {profiles[n]['base_url']}")
        sys.exit(0)
    if action == '':
        action = choose(names, current)
    elif action == 'toggle':
        action = names[(names.index(current) + 1) % len(names)] if current else names[0]
    elif action not in profiles:
        sys.exit(f'没有这个配置：{action}。可选：{", ".join(names)}')

    # 所有配置里出现过的字段都由本脚本管理：选中的写入，没有的删除，避免残留。
    managed = dict.fromkeys(k for p in profiles.values() for k in p)
    values = {k: profiles[action].get(k) for k in managed}
    if all(provider.get(k) == v for k, v in values.items()):
        print(f'当前已经是 {action}。')
        sys.exit(0)

    updated = edit_section(original, values)
    for k, v in values.items():
        if v is None:
            provider.pop(k, None)
        else:
            provider[k] = v
    if tomllib.loads(updated) != config:
        sys.exit('新配置校验失败，未写入。')
    write_atomic(config_file, updated)

    print(f'已切换到 {action}：')
    for k, v in profiles[action].items():
        print(f"  {k} = {mask(v) if k == 'experimental_bearer_token' else v}")
    print('重新打开 Codex 生效。')
except (tomllib.TOMLDecodeError, UnicodeError):
    sys.exit('无法解析 Codex 配置文件。')
except OSError as error:
    sys.exit(f'无法读写 Codex 配置文件：{error.strerror}（{error.filename}）')
PY
