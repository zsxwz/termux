#!/data/data/com.termux/files/usr/bin/sh
# Install an upstream OpenAI Codex binary in native Termux.
# Usage: ./install-codex.sh [latest|0.177.1|--clean]
set -eu

usage() {
  cat <<'HELP'
用法：./install-codex.sh [latest|版本号|--clean]

默认安装 OpenAI GitHub Releases 的最新稳定版。
例：./install-codex.sh
    ./install-codex.sh 0.177.1

--clean  离线清理旧版本缓存，保留 current 指向的发布包。
         指向已清理版本的备份链接将失效。

下载官方完整 musl 发布包（含 code-mode-host、exec-server 及配套资源），
校验 GitHub 提供的 SHA-256，备份并更新现有安装。
安装全局 Termux 环境与 root 使用规则到 ${CODEX_HOME:-$HOME/.codex}/AGENTS.md，
保留已有自定义内容，修改前备份；重复安装不会重复追加。
启动脚本会设置 Termux CA 证书路径；不修改登录信息、config.toml 或 shell 配置。
需要：curl python tar sha256sum mktemp install timeout（缺少时用 pkg 安装）。
HELP
}
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
case "${1:-latest}" in -h|--help) usage; exit 0 ;; esac
[ "$#" -le 1 ] || { usage >&2; exit 1; }

codex_prefix=${PREFIX:-/data/data/com.termux/files/usr}
[ "$codex_prefix" = /data/data/com.termux/files/usr ] || fail '请在原生 Termux 中运行。'
[ -x "$codex_prefix/bin/sh" ] || fail '未找到 Termux shell。'
command -v python >/dev/null 2>&1 || fail '缺少 python；请运行 pkg install python'
codex_real_dir="$codex_prefix/libexec/codex-official"

lock_install_dir() {
  # Keep the directory locked across subprocesses until the shell closes fd 9.
  exec 9< "$codex_real_dir"
  python -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
}

if [ "${1:-}" = --clean ]; then
  [ ! -L "$codex_real_dir" ] || fail '安装目录是符号链接，已停止清理。'
  if [ ! -e "$codex_real_dir" ]; then
    printf '没有可清理的旧版本缓存。\n'
    exit 0
  fi
  [ -d "$codex_real_dir" ] || fail '安装目录异常，已停止清理。'
  lock_install_dir
  python - "$codex_real_dir" <<'PY'
import json, re, shutil, sys
from pathlib import Path

root = Path(sys.argv[1])
release_name = re.compile(r'package-([0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?)\.[A-Za-z0-9]{8}')

def is_release(directory):
    match = release_name.fullmatch(directory.name)
    if not match or directory.is_symlink() or not directory.is_dir():
        return False
    package = directory / 'package'
    manifest = package / 'codex-package.json'
    if package.is_symlink() or manifest.is_symlink() or not manifest.is_file():
        return False
    try:
        metadata = json.loads(manifest.read_bytes())
    except (OSError, ValueError):
        return False
    return isinstance(metadata, dict) and metadata.get('version') == match[1]

current = root / 'current'
if not current.is_symlink():
    sys.exit('错误：找不到 current 链接，已停止清理。')
active = root / current.readlink()
if active.parent.parent != root or active.name != 'package' or not is_release(active.parent):
    sys.exit('错误：无法确认当前发布包，已停止清理。')

removed = 0
for directory in root.iterdir():
    if directory == active.parent or not is_release(directory):
        continue
    try:
        # The installer puts only package/ in each release directory.
        if list(directory.iterdir()) != [directory / 'package']:
            continue
        shutil.rmtree(directory)
    except OSError as error:
        sys.exit(f'错误：已清理 {removed} 个旧版本缓存，清理 {directory.name} 失败：{error.strerror}')
    removed += 1
print(f'已清理 {removed} 个旧版本缓存。')
PY
  exit 0
fi

case "$(uname -m)" in
  aarch64|arm64) codex_arch=aarch64 ;;
  x86_64|amd64) codex_arch=x86_64 ;;
  *) fail '当前架构没有此脚本支持的官方二进制。' ;;
esac
for codex_tool in curl tar sha256sum mktemp install timeout; do
  command -v "$codex_tool" >/dev/null 2>&1 || fail "缺少 $codex_tool；请运行 pkg install curl python tar coreutils"
done
codex_ca="$codex_prefix/etc/tls/cert.pem"
[ -r "$codex_ca" ] || fail '缺少 CA 证书；请运行 pkg install ca-certificates'

codex_requested=${1:-latest}
case "$codex_requested" in
  latest) codex_release_api=https://api.github.com/repos/openai/codex/releases/latest ;;
  *)
    codex_version=${codex_requested#rust-v}
    codex_version=${codex_version#v}
    printf '%s\n' "$codex_version" | python -c 'import re,sys; sys.exit(0 if re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?",sys.stdin.read().strip()) else 1)' || fail '版本号格式无效。'
    codex_release_api="https://api.github.com/repos/openai/codex/releases/tags/rust-v$codex_version"
    ;;
esac

umask 077
codex_stage=$(mktemp -d "$HOME/.codex-install.XXXXXXXX")
codex_binary_tmp=
codex_launcher_tmp=
cleanup() {
  [ -z "$codex_binary_tmp" ] || rm -f -- "$codex_binary_tmp"
  [ -z "$codex_launcher_tmp" ] || rm -f -- "$codex_launcher_tmp"
  rm -rf -- "$codex_stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$codex_stage"

printf '查询 OpenAI 官方发布版本……\n'
curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 60 --retry 2 "$codex_release_api" -o "$codex_stage/release.json"
python - "$codex_stage/release.json" "$codex_arch" > "$codex_stage/asset.txt" <<'PY'
import json,re,sys
with open(sys.argv[1]) as f:
    release=json.load(f)
tag=release.get('tag_name','')
if not re.fullmatch(r'rust-v[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?',tag):
    sys.exit('官方发布标签格式异常。')
name=f'codex-package-{sys.argv[2]}-unknown-linux-musl.tar.gz'
asset=next((a for a in release.get('assets',[]) if a['name']==name),None)
if asset is None:
    sys.exit('此版本缺少对应架构的官方完整发布包。')
url=asset.get('browser_download_url','')
if url != f'https://github.com/openai/codex/releases/download/{tag}/{name}':
    sys.exit('下载地址不是预期的 OpenAI 官方地址。')
digest=asset.get('digest','')
if not re.fullmatch(r'sha256:[0-9a-f]{64}',digest):
    sys.exit('官方未提供 SHA-256；为避免未校验安装，已停止。')
print(tag.removeprefix('rust-v'))
print(name)
print(url)
print(digest.removeprefix('sha256:'))
PY
{
  IFS= read -r codex_version
  IFS= read -r codex_asset
  IFS= read -r codex_url
  IFS= read -r codex_sha256
} < "$codex_stage/asset.txt"
printf '下载 Codex %s（%s）……\n' "$codex_version" "$codex_arch"
curl -fL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 300 --retry 2 "$codex_url" -o "$codex_stage/codex.tar.gz"
printf '%s  %s\n' "$codex_sha256" "$codex_stage/codex.tar.gz" | sha256sum -c -
# Validate the complete package and preserve the upstream directory layout.
python - "$codex_stage/codex.tar.gz" "$codex_stage/package" "$codex_version" "$codex_arch" <<'PY'
import json,sys,tarfile
from pathlib import Path, PurePosixPath
archive,destination,version,arch=sys.argv[1:]
with tarfile.open(archive) as t:
    for member in t.getmembers():
        path=PurePosixPath(member.name)
        if path.is_absolute() or '..' in path.parts or not (member.isfile() or member.isdir()):
            sys.exit('发布包包含不支持的文件或路径，停止安装。')
    t.extractall(destination, filter='data')
root=Path(destination)
with (root/'codex-package.json').open() as f: manifest=json.load(f)
if manifest.get('version')!=version or manifest.get('target')!=f'{arch}-unknown-linux-musl':
    sys.exit('发布包版本或架构不匹配。')
for name in ('codex','codex-code-mode-host','codex-exec-server'):
    binary=root/'bin'/name
    if not binary.is_file(): sys.exit(f'发布包缺少 {name}。')
    binary.chmod(0o755)
PY
mkdir "$codex_stage/check-home"
codex_actual=$(CODEX_HOME="$codex_stage/check-home" timeout 15 "$codex_stage/package/bin/codex" --version)
[ "$codex_actual" = "codex-cli $codex_version" ] || fail "二进制版本异常：$codex_actual"
CODEX_HOME="$codex_stage/check-home" timeout 15 "$codex_stage/package/bin/codex-code-mode-host" --help >/dev/null
CODEX_HOME="$codex_stage/check-home" timeout 15 "$codex_stage/package/bin/codex-exec-server" --help >/dev/null

mkdir -p "$codex_real_dir"
lock_install_dir
for codex_target in "$codex_prefix/bin/codex" "$codex_real_dir/codex" "$codex_real_dir/current" "$codex_real_dir/codex-code-mode-host" "$codex_real_dir/codex-exec-server" "$codex_prefix/bin/codex-code-mode-host" "$codex_prefix/bin/codex-exec-server"; do
  if [ -d "$codex_target" ] && [ ! -L "$codex_target" ]; then
    fail "目标是目录，停止安装：$codex_target"
  fi
done
codex_launcher_tmp=$(mktemp "$codex_prefix/bin/.codex.XXXXXXXX")
cat > "$codex_launcher_tmp" <<'LAUNCHER'
#!/data/data/com.termux/files/usr/bin/sh
# Use Termux's CA bundle while preserving explicit user overrides.
: "${SSL_CERT_FILE:=/data/data/com.termux/files/usr/etc/tls/cert.pem}"
: "${CODEX_CA_CERTIFICATE:=$SSL_CERT_FILE}"
export SSL_CERT_FILE CODEX_CA_CERTIFICATE
exec /data/data/com.termux/files/usr/libexec/codex-official/current/bin/codex "$@"
LAUNCHER
chmod 755 "$codex_launcher_tmp"

codex_backup=$(mktemp -d "$codex_real_dir/backup.XXXXXXXX")
for codex_old_name in codex codex-code-mode-host codex-exec-server; do
  codex_old="$codex_prefix/bin/$codex_old_name"
  if [ -e "$codex_old" ] || [ -L "$codex_old" ]; then
    cp -pP -- "$codex_old" "$codex_backup/$codex_old_name"
  fi
done
for codex_old_name in codex current codex-code-mode-host codex-exec-server; do
  codex_old="$codex_real_dir/$codex_old_name"
  if [ -e "$codex_old" ] || [ -L "$codex_old" ]; then
    cp -pP -- "$codex_old" "$codex_backup/libexec-$codex_old_name"
  fi
done
codex_release_dir=$(mktemp -d "$codex_real_dir/package-$codex_version.XXXXXXXX")
mv -- "$codex_stage/package" "$codex_release_dir/package"
# Atomic pointer switch keeps the main program and its helpers on one version.
python - "$codex_real_dir" "$codex_release_dir/package" "$codex_prefix/bin" "$codex_launcher_tmp" <<'PY'
import os,sys
from pathlib import Path
root,package,bindir,launcher=map(Path,sys.argv[1:])
current=root/'current'
old=os.readlink(current) if current.is_symlink() else None
links={
    current: str(package),
    root/'codex': 'current/bin/codex',
    root/'codex-code-mode-host': 'current/bin/codex-code-mode-host',
    root/'codex-exec-server': 'current/bin/codex-exec-server',
    Path(bindir)/'codex-code-mode-host': str(root/'current/bin/codex-code-mode-host'),
    Path(bindir)/'codex-exec-server': str(root/'current/bin/codex-exec-server'),
}
try:
    for target,source in links.items():
        temp=target.with_name(target.name+f'.install-{os.getpid()}')
        try:
            temp.symlink_to(source)
            os.replace(temp,target)
        finally:
            temp.unlink(missing_ok=True)
    os.replace(launcher,Path(bindir)/'codex')
except BaseException:
    if old is not None:
        temp=root/f'.current-rollback-{os.getpid()}'
        temp.symlink_to(old)
        os.replace(temp,current)
    raise
PY
CODEX_HOME="$codex_stage/check-home" "$codex_prefix/bin/codex" --version
exec 9<&-
cat > "$codex_stage/termux-agents.md" <<'AGENTS'
# 全局环境与用户偏好

## Android / Termux 环境

- 本机是 Android 上的原生 Termux，不是常规 GNU/Linux 发行版。不要照搬桌面或服务器 Linux 的路径、二进制、服务管理及权限假设。
- 2026-12 检测基线：OnePlus PLC110，Android 17 / API 37，aarch64 / arm64-v8a，Termux 0.119.0-beta.3；版本可能随升级变化，必要时重新验证。
- HOME 为 `/data/data/com.termux/files/home`，PREFIX 为 `/data/data/com.termux/files/usr`。优先使用 `$HOME`、`$PREFIX` 和 `$TMPDIR`，不要假定 `/usr`、`/usr/bin` 或标准 Linux 临时目录可用。`/bin` 指向 Android 的 `/system/bin`。
- 原生工具使用 Android/Bionic 和 `/system/bin/linker64`。优先选择 Termux 或 Android ARM64 软件包，不能假定普通 GNU/Linux/glibc 二进制可以直接运行；glibc、proot 等兼容环境需先核实。
- `/sdcard` / 共享存储挂载带 `noexec`；代码、可执行程序、虚拟环境及需要 Unix 文件语义的项目优先放在 Termux 私有目录。
- 普通命令以 Termux 应用 UID 运行，受 Android 应用沙箱、SELinux Enforcing 和 seccomp 限制。已观察到普通权限读取 `/proc/version` 被拒绝；权限拒绝并不代表工具损坏。
- 不要假定 systemd、systemctl、Docker 或常规 Linux 容器环境存在；按任务检查实际能力。长期后台任务也需考虑 Android 的电池与进程管理。

## Root 使用约束

- 用户明确要求：不要随意执行 `su -c`。默认始终使用普通 Termux 权限，不为方便或遇到权限拒绝就自动提权。
- 使用 `su`、`su -c`、`tsu` 或其他等效提权方式前，应说明具体命令、目的及必要性并征得用户明确同意；若用户已明确授权当前操作所需的具体提权范围，可在该范围内继续，无须重复询问。设备已 root 或曾做过 root 检测，不构成后续操作的提权授权。
- 不得通过提权绕过拒绝，也不要擅自关闭 SELinux、调整系统安全设置、重挂载系统分区或修改 root 配置。
AGENTS
python - "$codex_stage/termux-agents.md" "${CODEX_HOME:-$HOME/.codex}" <<'PY'
import os,sys,tempfile
from pathlib import Path

template,home=map(Path,sys.argv[1:])
home.mkdir(parents=True,exist_ok=True)
target=home/'AGENTS.md'
if target.is_symlink() or (target.exists() and not target.is_file()):
    sys.exit('全局 AGENTS.md 是符号链接或非普通文件，请手动处理；Codex 二进制已安装。')
begin=b'<!-- BEGIN termux-codex global preferences -->\n'
end=b'<!-- END termux-codex global preferences -->\n'
block=begin+template.read_bytes()+end
existed=target.exists()
old=target.read_bytes() if existed else b''
if begin in old or end in old:
    if old.count(begin)!=1 or old.count(end)!=1 or old.index(begin)>old.index(end):
        sys.exit('全局 AGENTS.md 的脚本管理标记不完整，未改写；Codex 二进制已安装。')
    start=old.index(begin)
    stop=old.index(end)+len(end)
    updated=old[:start]+block+old[stop:]
else:
    separator=(b'\n' if old.endswith(b'\n') else b'\n\n') if old else b''
    updated=old+separator+block
if updated==old:
    print(f'全局规则已是最新：{target}')
else:
    if existed:
        fd,backup=tempfile.mkstemp(prefix='AGENTS.md.backup.',dir=home)
        with os.fdopen(fd,'wb') as f:
            f.write(old)
        print(f'全局规则原文件备份：{backup}')
    fd,temporary=tempfile.mkstemp(prefix='.AGENTS.md.install.',dir=home)
    try:
        with os.fdopen(fd,'wb') as f:
            f.write(updated)
        os.replace(temporary,target)
    finally:
        Path(temporary).unlink(missing_ok=True)
    print(f'全局规则已安装：{target}')
PY
printf '\n安装完成。\n启动命令：codex\n启动脚本：%s/bin/codex\n官方完整发布包：%s/current\n原安装备份：%s\n' "$codex_prefix" "$codex_real_dir" "$codex_backup"
printf '\n使用空白配置测试网络（不读取现有登录信息）……\n'
CODEX_HOME="$codex_stage/check-home" timeout 45 "$codex_prefix/bin/codex" doctor --network-only --json > "$codex_stage/network.json" 2> "$codex_stage/network.err" || true
python - "$codex_stage/network.json" <<'PY'
import json,sys
try:
    with open(sys.argv[1]) as f: report=json.load(f)
    checks=report['checks']
    http=checks['network.provider_reachability']
    ws=checks['network.websocket_reachability']
    print('HTTPS：'+('通过' if http['status']=='ok' else '未通过，请检查网络或证书。'))
    error=ws.get('details',{}).get('handshake transport error','')
    if ws['status']=='ok' or '401' in error:
        print('WebSocket：可达（空白配置下未认证的 401 属正常现象）。')
    else:
        print('WebSocket：未通过，HTTPS 回退可能仍可用。')
except (OSError, ValueError, KeyError, TypeError):
    print('网络诊断未完成；二进制已安装，可稍后重试。')
PY
printf '\n现在可以运行 codex；首次使用按提示登录。\n'
