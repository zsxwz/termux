#!/usr/bin/env bash
# 用法：bash install-nali.sh。可用 NALI_BIN_DIR 指定可执行文件的安装目录。
set -euo pipefail

die() {
    echo "错误：$*" >&2
    exit 1
}

# 固定官方发行版及其 .gz 校验值，升级时需一起更新。
version=v0.8.1
[[ $(uname -s) == Linux ]] || die "仅支持 Linux 和 Termux"
case $(uname -m) in
    x86_64|amd64)
        arch=amd64
        digest=aaacda97a18d19678eb549b89b285adfe9eeddbb829e925ce92c7e41850fbc78
        ;;
    aarch64|arm64)
        arch=armv8
        digest=ea28a481de825f86f8fa3d77dc0b91fccede99020511b7b2e3aca124beacb764
        ;;
    *) die "不支持的架构：$(uname -m)" ;;
esac

for cmd in curl gzip sha256sum sed grep awk flock mktemp; do
    command -v "$cmd" >/dev/null || die "缺少命令 $cmd"
done

if [[ -n ${NALI_BIN_DIR:-} ]]; then
    bin_dir=$NALI_BIN_DIR
elif [[ ${PREFIX:-} == */com.termux/files/usr ]]; then
    bin_dir=$PREFIX/bin
elif (( EUID == 0 )); then
    bin_dir=/usr/local/bin
else
    bin_dir=$HOME/.local/bin
fi
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/nali
data_dir=${XDG_DATA_HOME:-$HOME/.local/share}/nali
mkdir -p "$bin_dir" "$config_dir" "$data_dir"
exec 9<"$data_dir"
flock -n 9 || die "另一个进程正在更新 Nali 数据库"

# 临时文件与各自目标在同一文件系统，验证后逐个原子替换。
cleanup() {
    if [[ -n ${work:-} ]]; then rm -rf -- "$work"; fi
    if [[ -n ${stage:-} ]]; then rm -rf -- "$stage"; fi
    if [[ -n ${new_config:-} ]]; then rm -f -- "$new_config"; fi
}
work=$(mktemp -d "$bin_dir/.nali.XXXXXXXX")
stage=
new_config=
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
stage=$(mktemp -d "$data_dir/.update.XXXXXXXX")
new_config=$(mktemp "$config_dir/.config.XXXXXXXX")
export XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$stage"
db=$stage/nali
nali=$work/nali

download() {
    curl -q -fsSL --proto '=https' --retry 2 --connect-timeout 15 \
        --max-time 180 -o "$2" "$1"
    [[ -s $2 ]] || die "下载文件为空：$1"
}

echo "下载 Nali $version (linux-$arch)"
release=https://github.com/zu1k/nali/releases/download/$version
download "$release/nali-linux-$arch-$version.gz" "$work/nali.gz"
echo "$digest  $work/nali.gz" | sha256sum -c -
gzip -dc "$work/nali.gz" > "$nali"
chmod 755 "$nali"
"$nali" info >/dev/null

qqwry=https://github.com/metowolf/qqwry.dat/releases/latest/download/qqwry.dat
ip2region=https://cdn.jsdelivr.net/gh/lionsoul2014/ip2region@master/data/ip2region_v4.xdb
cdn=https://cdn.jsdelivr.net/gh/4ft35t/cdn/src/cdn.yml
zx_path=gh/QiuSimons/OpenWrt-Add@master/apps/appdpi/openwrt/geoip-zxipv6wry/ipv6wry.db

# Nali 自定义下载地址接受解压后的 .db。仅在 ZX 条目没有自定义源时补充。
add_zx_urls() {
    awk -v path="$zx_path" '
        function finish_zx() {
            if (zx && !custom) {
                print indent "download-urls:"
                print indent "    - https://cdn.jsdelivr.net/" path
                print indent "    - https://fastly.jsdelivr.net/" path
            }
            zx = 0
        }
        /^[[:space:]]*-[[:space:]]+name:|^[[:alnum:]_-]+:/ { finish_zx() }
        $1 == "-" && $2 == "name:" && $3 == "zxipv6wry" {
            zx = 1
            custom = 0
            indent = sprintf("%*s", index($0, "name:") - 1, "")
        }
        zx && $1 == "download-urls:" { custom = 1 }
        { print }
        END { finish_zx() }
    '
}

config=$config_dir/config.yaml
source_config=$XDG_CONFIG_HOME/nali/config.yaml
if [[ -s $config ]]; then source_config=$config; fi
sed -e "s|https://gh-release\.zu1k\.com/HMBSbige/qqwry/qqwry\.dat|$qqwry|g" \
    -e "s|https://cdn\.jsdelivr\.net/gh/lionsoul2014/ip2region/data/ip2region\.xdb|$ip2region|g" \
    -e 's|lionsoul2014/ip2region/master/data/ip2region\.xdb|lionsoul2014/ip2region/master/data/ip2region_v4.xdb|g' \
    "$source_config" | add_zx_urls > "$new_config"

echo "更新纯真 IPv4、ip2region、CDN 和 ZX IPv6 库"
download "$qqwry" "$db/qqwry.dat"
download "$ip2region" "$db/ip2region.xdb"
download "$cdn" "$db/cdn.yml"
add_zx_urls < "$XDG_CONFIG_HOME/nali/config.yaml" > "$work/mirrors.yaml"
mv "$work/mirrors.yaml" "$XDG_CONFIG_HOME/nali/config.yaml"
"$nali" update --db zxipv6wry

for file in qqwry.dat ip2region.xdb cdn.yml zxipv6wry.db; do
    [[ -s $db/$file ]] || die "$file 下载失败"
done

# Nali 更新失败也可能返回 0，使用临时配置逐库检查实际查询结果。
export NALI_DB_IP4=qqwry NALI_DB_IP6=zxipv6wry NALI_DB_CDN=cdn
check_query() {
    local result
    result=$("$nali" -j "$2")
    grep -Eq "\"text\":\"[^\"]+\",\"source\":\"$1\"" <<< "$result" \
        || die "$1 查询验证失败"
    echo "$1 查询通过"
}
check_query qqwry 8.8.8.8
NALI_DB_IP4=ip2region check_query ip2region 223.5.5.5
check_query zxipv6wry 2400:3200::1
check_query cdn 15cdn.com

cp "$new_config" "$XDG_CONFIG_HOME/nali/config.yaml"
"$nali" info >/dev/null
mv -f "$db"/{qqwry.dat,ip2region.xdb,cdn.yml,zxipv6wry.db} "$data_dir/"
mv -f "$new_config" "$config"
mv -f "$nali" "$bin_dir/nali"
echo "安装完成：$bin_dir/nali $version"
echo "数据库目录：$data_dir"
if [[ :$PATH: != *":$bin_dir:"* ]]; then
    printf '当前终端可执行：export PATH=%q:$PATH\n' "$bin_dir"
fi
