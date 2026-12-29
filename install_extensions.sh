#!/usr/bin/env bash
# 安裝四個擴充到 pg_config 所指的 PostgreSQL 19 目錄：
#   chifusongshu 0.2.0：下載 GitHub Release 的 pg19 linux x86_64 套件並核對 sha256。
#   lanque 0.2.0、shihu 0.1.0、heixiong 0.1.1：這三個版本的 Release 沒有附套件，
#   從各自的版本標籤下載原始碼，用 cargo-pgrx 0.19.5 建置後安裝。
#
# 用法：./install_extensions.sh [pg_config 路徑]
# 需要 git、curl、tar、Rust 工具鏈與 cargo-pgrx 0.19.5：
#   cargo install cargo-pgrx --version 0.19.5 --locked
# 寫入 PostgreSQL 安裝目錄通常需要系統管理員權限，例如以系統管理員身分執行本腳本。
# 本腳本只安裝擴充檔案，不會建立資料庫，也不會執行 CREATE EXTENSION。
set -euo pipefail

PG_CONFIG="${1:-${PG_CONFIG:-pg_config}}"
LIBDIR="$("$PG_CONFIG" --pkglibdir)"
EXTDIR="$("$PG_CONFIG" --sharedir)/extension"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 755 "$WORK"
# cargo-pgrx 會檢查 PGRX_HOME 存在；建置本身使用 --pg-config 指定的 PostgreSQL
export PGRX_HOME="${PGRX_HOME:-$WORK/pgrx}"
mkdir -p "$PGRX_HOME"
if [[ ! -f "$PGRX_HOME/config.toml" ]]; then
  printf '[configs]\npg19 = "%s"\n' "$(command -v "$PG_CONFIG" || echo "$PG_CONFIG")" > "$PGRX_HOME/config.toml"
fi

install_from_dir() {
  local ext="$1" dir="$2"
  local so ctl
  so="$(find "$dir" -name "$ext.so" | head -1)"
  ctl="$(find "$dir" -name "$ext.control" | head -1)"
  if [[ -z "$so" || -z "$ctl" ]]; then
    echo "找不到 $ext 的建置結果" >&2
    exit 1
  fi
  install -m 755 "$so" "$LIBDIR/$ext.so"
  install -m 644 "$ctl" "$EXTDIR/$ext.control"
  for f in "$(dirname "$ctl")"/$ext--*.sql; do
    install -m 644 "$f" "$EXTDIR/$(basename "$f")"
  done
  echo "已安裝 $ext"
}

# chifusongshu：發布套件
ext=chifusongshu
base="https://github.com/bunko666-cloud/$ext/releases/download/v0.2.0"
pkg="$ext-v0.2.0-pg19-linux-x86_64.tar.gz"
curl -fsSL -o "$WORK/$pkg" "$base/$pkg"
curl -fsSL -o "$WORK/$pkg.sha256" "$base/$pkg.sha256"
(cd "$WORK" && sha256sum -c "$pkg.sha256")
mkdir -p "$WORK/$ext"
tar -xzf "$WORK/$pkg" -C "$WORK/$ext"
install_from_dir "$ext" "$WORK/$ext"

# lanque、shihu、heixiong：從版本標籤建置
for spec in lanque:v0.2.0 shihu:v0.1.0 heixiong:v0.1.1; do
  ext="${spec%%:*}"
  tag="${spec##*:}"
  curl -fsSL -o "$WORK/$ext.tar.gz" "https://github.com/bunko666-cloud/$ext/archive/refs/tags/$tag.tar.gz"
  mkdir -p "$WORK/src-$ext"
  tar -xzf "$WORK/$ext.tar.gz" -C "$WORK/src-$ext" --strip-components=1
  # 以系統管理員身分執行時，建置仍用原本使用者的 Rust 工具鏈
  if [[ "$(id -u)" == 0 && -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then
    chown -R "$SUDO_USER" "$WORK/src-$ext"
    (cd "$WORK/src-$ext" && runuser -u "$SUDO_USER" -- env "PGRX_HOME=$PGRX_HOME" cargo pgrx package --pg-config "$PG_CONFIG")
  else
    (cd "$WORK/src-$ext" && cargo pgrx package --pg-config "$PG_CONFIG")
  fi
  install_from_dir "$ext" "$WORK/src-$ext/target"
done

echo "接著在目標資料庫執行：CREATE EXTENSION lanque; CREATE EXTENSION chifusongshu; CREATE EXTENSION shihu; CREATE EXTENSION heixiong;"
