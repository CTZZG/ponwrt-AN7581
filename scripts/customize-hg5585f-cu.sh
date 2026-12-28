#!/usr/bin/env bash
set -euo pipefail

# Post-customize overlay for FiberHome HG5585F-CU minimal gateway build.
# Runs after upstream scripts/customize.sh inside CI/build workspace so upstream
# files remain clean for conflict-free git merges.

echo "=== [HG5585F-CU Minimal] Applying lean gateway overlay ==="

# 1. Strip unneeded BTF/DEBUG_INFO/BPF_EVENTS kernel flags from an7581/config-6.18
KCFG="./target/linux/airoha/an7581/config-6.18"
if [ -f "$KCFG" ]; then
    echo "--> Stripping kernel DEBUG_INFO/BTF/BPF_EVENTS from ${KCFG}..."
    sed -i \
        -e '/^CONFIG_DEBUG_INFO=/d' \
        -e '/^CONFIG_DEBUG_INFO_BTF=/d' \
        -e '/^CONFIG_DEBUG_INFO_BTF_MODULES=/d' \
        -e '/^# CONFIG_DEBUG_INFO_REDUCED is not set$/d' \
        -e '/^CONFIG_MODULE_ALLOW_BTF_MISMATCH=/d' \
        -e '/^CONFIG_BPF_EVENTS=/d' \
        "$KCFG"
fi

# 2. Remove unused rootfs overlay assets (Vantage, IPTV, AWAvenue, Honk, Tailscale, SideStore)
echo "--> Pruning unused files/ assets (Vantage, IPTV, AWAvenue, Honk, Tailscale, SideStore)..."
rm -rf \
    ./files/etc/config/vantage \
    ./files/etc/config/vantage_theme \
    ./files/usr/lib/lua/luci/i18n/vantage*.lmo \
    ./files/usr/share/luci/menu.d/luci-app-vantage.json \
    ./files/usr/share/rpcd/acl.d/luci-app-vantage.json \
    ./files/usr/share/rpcd/acl.d/luci-theme-vantage.json \
    ./files/usr/share/rpcd/ucode/luci.vantage \
    ./files/usr/share/ucode/luci/template/themes/vantage \
    ./files/www/luci-static/vantage \
    ./files/www/luci-static/resources/vantage \
    ./files/www/luci-static/resources/vantage-theme \
    ./files/www/luci-static/resources/menu-vantage.js \
    ./files/www/luci-static/resources/view/vantage \
    ./files/www/iptv.m3u \
    ./files/etc/hotplug.d/iface/95-iptv-m3u-ip \
    ./files/etc/awavenue-whitelist.txt \
    ./files/usr/libexec/awavenue-ads.sh \
    ./files/usr/share/awavenue \
    ./files/usr/bin/sb \
    ./files/usr/bin/sb-bonk \
    ./files/usr/bin/sb-honk \
    ./files/usr/libexec/honk-ppe-gate.sh \
    ./files/etc/init.d/tailscale \
    ./files/etc/nftables.d/30-sidestore.nft \
    ./package/luci-theme-footstrap

# 3. Apply custom lean files-custom/ onto files/
echo "--> Overlaying files-custom/ onto files/..."
cp -a ./files-custom/. ./files/
chmod 0755 ./files/etc/uci-defaults/99-custom-settings

# 3.5. Strip unused host bindgen-cli build dep from feeds/packages/net/smartdns/Makefile
# smartdns-ui compiles via Cargo (plugin/smartdns-ui/build.rs uses the Rust bindgen library
# crate directly against host libclang, never the external bindgen-cli binary). Stripping
# PACKAGE_smartdns-ui:rust-bindgen/host avoids upstream rust-bindgen-0.72.1-vendor.tar.zst
# hash mismatch and eliminates unnecessary host compilation.
SMARTDNS_MK="./feeds/packages/net/smartdns/Makefile"
if [ -f "$SMARTDNS_MK" ]; then
    if grep -q 'PACKAGE_smartdns-ui:rust-bindgen/host' "$SMARTDNS_MK"; then
        echo "--> Stripping unused PACKAGE_smartdns-ui:rust-bindgen/host from ${SMARTDNS_MK}..."
        sed -i 's/[[:space:]]*PACKAGE_smartdns-ui:rust-bindgen\/host//g' "$SMARTDNS_MK"
    fi
fi

# 4. Ensure SmartDNS feeds packages are indexed cleanly
rm -f ./tmp/.packageinfo ./tmp/.config-package.in 2>/dev/null || true

echo "=== [HG5585F-CU Minimal] Overlay complete ==="
