include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-tailscale-lua
PKG_VERSION:=1.0.0-10
PKG_RELEASE:=1

PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=crossgg

LUCI_TITLE:=LuCI support for Tailscale (Lua backend, OpenWrt 21.02)
LUCI_DESCRIPTION:=Lua LuCI interface that drives an already installed Tailscale daemon (no ucode, no rpcd plugin required).
LUCI_DEPENDS:=+luci-base
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
