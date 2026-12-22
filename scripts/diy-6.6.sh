#!/bin/bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

# OpenClash LuCI package (latest stable release from master).
# Remove the feed symlink so OpenWrt builds our package with the embedded core.
rm -rf package/feeds/luci/luci-app-openclash package/luci-app-openclash /tmp/OpenClash
git clone --depth=1 https://github.com/vernesong/OpenClash.git /tmp/OpenClash
cp -a /tmp/OpenClash/luci-app-openclash package/luci-app-openclash
grep -q '^PKG_BUILD_DEPENDS:=' package/luci-app-openclash/Makefile || \
  sed -i '/^PKG_BUILD_DIR:=/a PKG_BUILD_DEPENDS:=luci-base/host' package/luci-app-openclash/Makefile

# Embed the arm64 Mihomo/Meta core, so OpenClash works immediately after flashing.
mkdir -p package/luci-app-openclash/root/etc/openclash/core
curl --fail --location --retry 3 \
  https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-arm64.tar.gz \
  -o /tmp/openclash-core.tar.gz
tar -xzf /tmp/openclash-core.tar.gz -C /tmp
install -m 0755 /tmp/clash package/luci-app-openclash/root/etc/openclash/core/clash_meta

# LuCI lightweight file manager from openwrt-24.10 (compatible with 24.10 LuCI;
# openwrt/luci master requires baseclass.js which is absent in 24.10).
rm -rf package/feeds/luci/luci-app-filemanager package/luci-app-filemanager /tmp/luci-upstream
git clone --depth=1 --branch openwrt-24.10 https://github.com/openwrt/luci.git /tmp/luci-upstream
cp -a /tmp/luci-upstream/applications/luci-app-filemanager package/luci-app-filemanager
sed -i 's|^include \.\./\.\./luci\.mk$|include $(TOPDIR)/feeds/luci/luci.mk|' package/luci-app-filemanager/Makefile
grep -q '^include \$(TOPDIR)/feeds/luci/luci\.mk$' package/luci-app-filemanager/Makefile

# Device-specific UI polish used by known-good TL-7DR7299 builds.
sed -i '/"mediatek"\/\*|"mvebu"\/\*)/i "mediatek/filogic_a73")\n\tcpu_freq="1.8GHz" ;;' \
  package/emortal/autocore/files/generic/cpuinfo

# Tune MT7992 Wi-Fi defaults to avoid Apple iPad/iOS ADDBA resource exhaustion
# (peer_addba_rsp_action: add ori resrc fail) while preserving EHT160 / Wi-Fi 7 speeds.
mtwifi_defs="package/mtk/applications/mtwifi-cfg/files/mtwifi-cfg/mtwifi_defs.lua"
mtwifi_cfg="package/mtk/applications/mtwifi-cfg/files/mtwifi-cfg/mtwifi_cfg"
mtwifi_js="package/mtk/applications/luci-app-mtwifi-cfg/root/usr/share/luci-app-mtwifi-cfg/wireless-mtk.js"

sed -i 's/\["APSDCapable"\] = "1"/["APSDCapable"] = "0"/' "$mtwifi_defs"
sed -i 's/\["HT_BAWinSize"\] = "1024"/["HT_BAWinSize"] = "256"/' "$mtwifi_defs"
grep -q '\["APSDCapable"\] = "0"' "$mtwifi_defs"
grep -q '\["HT_BAWinSize"\] = "256"' "$mtwifi_defs"

sed -i 's/set_dat(dats, apidx, "HT_BAWinSize", 1024)/set_dat(dats, apidx, "HT_BAWinSize", 256)/' "$mtwifi_cfg"
grep -q 'set_dat(dats, apidx, "HT_BAWinSize", 256)' "$mtwifi_cfg"
! grep -q 'set_dat(dats, apidx, "HT_BAWinSize", 1024)' "$mtwifi_cfg"

python3 -c '
import sys
p = sys.argv[1]
txt = open(p).read()
old = """\t\t\t\t\to = ss.taboption(\x27advanced\x27, form.Flag, \x27uapsd\x27, _(\x27U-APSD\x27));
\t\t\t\t\to.depends(\x27mode\x27, \x27ap\x27);
\t\t\t\t\to.default = o.enabled;"""
new = """\t\t\t\t\to = ss.taboption(\x27advanced\x27, form.Flag, \x27uapsd\x27, _(\x27U-APSD\x27));
\t\t\t\t\to.depends(\x27mode\x27, \x27ap\x27);
\t\t\t\t\to.default = o.disabled;"""
assert txt.count(old) == 1, f"Expected 1 uapsd default block in {p}"
open(p, "w").write(txt.replace(old, new, 1))
' "$mtwifi_js"

for dat in package/mtk/drivers/wifi-profile/files/mt7992/*.dat \
           package/mtk/drivers/wifi-profile/files/mt7992/*/*.dat; do
  [ -f "$dat" ] || continue
  sed -i -E \
    -e 's/^APSDCapable=1;1$/APSDCapable=0;0/' \
    -e 's/^APSDCapable=1$/APSDCapable=0/' \
    -e 's/^HT_BAWinSize=1024;1024$/HT_BAWinSize=256;256/' \
    -e 's/^HT_BAWinSize=1024$/HT_BAWinSize=256/' \
    "$dat"
done

# Apply baked-in MT7992 Wi-Fi 7 (WPA3/PMF WTBL, teardown, 18 security fixes) & mt_hwifi BMC patches.
mkdir -p package/mtk/drivers/mt_wifi7/patches package/mtk/drivers/mt_hwifi/patches
cp -f "$repo_dir/patches/6.6/mt_wifi7/"*.patch package/mtk/drivers/mt_wifi7/patches/
cp -f "$repo_dir/patches/6.6/mt_hwifi/"*.patch package/mtk/drivers/mt_hwifi/patches/
ls -la package/mtk/drivers/mt_wifi7/patches/ package/mtk/drivers/mt_hwifi/patches/

# Disable non-stock cpu->ge PPE ping-pong in mtkhnat to avoid WAN stall black-hole.
for p in "$repo_dir/patches/6.6/mtk_hnat/"*.patch; do
  [ -f "$p" ] || continue
  patch --batch --fuzz=0 -p1 -d target/linux/mediatek/files-6.6 < "$p"
done

# Apply post-series kernel patches for sent_ppd, unified multi-PPE allocation,
# foe_flow WHNAT TX binding, ownership guards, safe delete/cache-clr/COW, and QDMA ring/TX order.
mkdir -p target/linux/mediatek/patches-6.6
cp -f "$repo_dir/patches/6.6/kernel/"*.patch target/linux/mediatek/patches-6.6/
ls -la target/linux/mediatek/patches-6.6/99999*.patch

# Backport Dropbear CVE-2026-146431 ECDSA timing side-channel fixes onto Dropbear 2025.89.
mkdir -p package/network/services/dropbear/patches
cp -f "$repo_dir/patches/6.6/dropbear/"*.patch package/network/services/dropbear/patches/
ls -la package/network/services/dropbear/patches/92*.patch
