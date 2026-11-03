include $(TOPDIR)/rules.mk

PKG_NAME:=tailscale
PKG_VERSION:=1.104.5
PKG_RELEASE:=1
PKG_LICENSE:=BSD-3-Clause
PKG_CPE_ID:=cpe:/a:tailscale:tailscale

# The preparation step cross-compiles and tests this static Go executable.
# It is already stripped by the Go linker; avoid passing it through C strip.
RSTRIP:=:

include $(INCLUDE_DIR)/package.mk

define Package/tailscale
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=VPN
  TITLE:=Tailscale combined CLI and daemon
  URL:=https://tailscale.com
  DEPENDS:=@aarch64 +ca-bundle +kmod-tun
  PROVIDES:=tailscaled
endef

define Package/tailscale/description
  Tailscale 1.104.5 built from upstream source with a combined CLI and daemon.
endef

define Package/tailscale/conffiles
/etc/config/tailscale
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/tailscale/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/etc/init.d $(1)/etc/config $(1)/lib/upgrade/keep.d
	$(INSTALL_BIN) ./files/tailscaled $(1)/usr/sbin/tailscaled
	$(LN) tailscaled $(1)/usr/sbin/tailscale
	$(INSTALL_BIN) ./files/tailscale.init $(1)/etc/init.d/tailscale
	$(INSTALL_CONF) ./files/tailscale.conf $(1)/etc/config/tailscale
	$(INSTALL_DATA) ./files/tailscale.keep $(1)/lib/upgrade/keep.d/tailscale
endef

$(eval $(call BuildPackage,tailscale))
