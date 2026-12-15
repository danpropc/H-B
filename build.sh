#!/usr/bin/env sh
# Build flashable KernelSU module ZIP for H&B (Hotspot and Battery manager)
set -eu

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$ROOT_DIR/module"
DIST_DIR="$ROOT_DIR/dist"

VERSION="$(awk -F'=' '$1=="version"{print $2}' "$MOD_DIR/module.prop")"
OUT_ZIP="$DIST_DIR/HnB-KSU-${VERSION}.zip"

mkdir -p "$DIST_DIR"
rm -f "$OUT_ZIP"

# Đảm bảo quyền thực thi chuẩn cho các script trong module
chmod 0755 "$MOD_DIR/customize.sh" "$MOD_DIR/service.sh" "$MOD_DIR/boot-completed.sh" "$MOD_DIR/action.sh" "$MOD_DIR/uninstall.sh"
chmod 0755 "$MOD_DIR/bin/"*.sh
chmod 0755 "$MOD_DIR/system/bin/hguard"
chmod 0644 "$MOD_DIR/module.prop" "$MOD_DIR/bin/default.conf" "$MOD_DIR/bin/adblock_base.conf" "$MOD_DIR/webroot/"*

# Đóng gói ZIP với module.prop nằm ngay tại thư mục gốc của ZIP (chuẩn KernelSU/Magisk)
(
  cd "$MOD_DIR"
  zip -r9 "$OUT_ZIP" \
    module.prop \
    customize.sh \
    service.sh \
    boot-completed.sh \
    action.sh \
    uninstall.sh \
    bin \
    system \
    webroot \
    -x '*.DS_Store' '*.swp'
)

echo "Built flashable KernelSU module: $OUT_ZIP"
ls -lh "$OUT_ZIP"
