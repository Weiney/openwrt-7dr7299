# TP-Link TL-7DR7299 v1 自用精简固件

基于 `padavanonly/immortalwrt-mt798x-6.6` 的
`mt798x-mt799x-6.6-mtwifi` 分支（`30fbc1d6de`，Linux `6.6.94`），通过 GitHub Actions 编译。

## 固件信息

- 设备：TP-Link TL-7DR7299 v1（`tplink,tl-7dr7299-v1`）
- SoC：MediaTek MT7988A（Cortex-A73）
- Wi-Fi：MediaTek MT7992 闭源 `mtwifi` 驱动（Radio 1 `iPA/iLNA`，Radio 2 `ePA/eLNA`）
- 默认管理地址：`192.168.6.1`
- 默认用户：`root`
- 初始密码：空；首次登录后请立即设置密码

## 内置功能

- iStore 软件商店
- OpenClash（最新稳定版 + 内置 arm64 Mihomo/Meta 核心）
- MediaTek TurboACC/HNAT/WED 网络加速
- 网页终端 ttyd
- USB 存储、Samba4 文件共享（ext4/exFAT/NTFS3）
- nlbwmon 带宽统计
- UPnP/NAT-PMP
- LuCI 文件管理器（`openwrt-24.10` 分支，完整兼容 24.10 LuCI）
- Tailscale `1.106.7` 与同一内核编译的 `kmod-tun`
- SFTP、htop、jq 等维护工具

未加入 PassWall、Docker、EasyTier、OpenList、磁盘管理等非必要组件。

## 驱动、内核与安全修复

相比早期 `6b7374feb` 底座，本固件额外集成以下修复：

1. **上游底座升级至 `30fbc1d6de`（Linux 6.6.94）**
   - MT7988 SFP/PCS 兼容与光猫棒修复（`999-2781`–`999-2785`，含上游 `sfp.c` 回移、XGS-PON 兼容与 `mtk-lynxi` 链路保护）
   - `netifd` `sbin/ifdown` 符号链接权限修复（解决接口重载时 `notify_proto Permission denied`）
   - `rpcd` `mtkwifi` 启动修复与 `luci-app-turboacc-mtk` UI/i18n/启停脚本改进
2. **11 项固化 HNAT / WED / ETH / Wi-Fi 7 稳定性补丁**（均通过 `--fuzz=0` 校验）
   - Wi-Fi 7 WPA3/PMF WTBL 组密钥安装、双频卸载竞态与 BMC 帧绕过 WED/HNAT（`980`、`980-110`、`070`）
   - 禁用非原厂 `do_hnat_cpu_to_ge()` 与每 RX 描述符重置 `sent_ppd`（`010`、`999991`），避免代理/大下载停流黑洞
   - 统一多 PPE 表分配、回移 MediaTek `foe_flow` 软件暂存与 TX `dmac`/CT 归属守卫（`999992`、`999993`、`999995`），根治 PPE1 无线下行跨终端错绑
   - 修复 SMA 定时器竞态、安全 `__entry_delete()` / `__hnat_cache_clr()` / `skb_cow_head()` 与 QDMA `fq_ring` 越界 / TX 描述符写序（`999994`、`999996`、`999997`）
3. **MT7992 Wi-Fi 默认参数调优**
   - `mtwifi_defs.lua`、`mtwifi_cfg`、LuCI 界面与 MT7992 默认配置将 `APSDCapable` 调整为 `0`、`HT_BAWinSize` 调整为 `256`（保留 `EHT160` 与 Wi-Fi 7 速率），避免 Apple iPad/iOS 触发 `peer_addba_rsp_action: add ori resrc fail` 单终端卡死
4. **18 项 `mt_wifi7` 无线驱动安全补丁**（移植自上游 `711843c`，`990-025`–`990-042`）
   - 替换弱 LFSR 随机数与 `GenRandom` 为内核 `get_random_bytes()`
   - 修复 OWE/EAPOL/SAE/WPS/PMF/IAPP/WNM/GAS/RRM/FT/CSA/分片重组与 RSN 协商边界及状态机漏洞
5. **Dropbear `CVE-2026-146431` 安全修复**（`920`–`922`）
   - 回移上游 `m_mp_burn()`、`ltc_ecc_mulmod_timing` 常量时间修复与 ECDSA 签名随机化
6. **USB Extroot 安全 `sysupgrade` 修复**
   - 移除上游在 `sbin/sysupgrade` Stage 1 中提前执行的 `rmmod xhci-mtk-hcd`（避免在使用 USB Extroot `/overlay` 时提前卸载 USB 控制器导致 `ubus call system sysupgrade` 失败并中断刷机）
   - 将 `/sbin/rmmod`（自动连同 `/sbin/kmodloader` 及依赖库）拷入 ramfs，并在 `lib/upgrade/stage2` 的 `switch_to_ramfs()` 卸载 `/overlay` 后安全执行 `/sbin/rmmod xhci-mtk-hcd`
   - 在 `lib/upgrade/nand.sh` 的 `nand_upgrade_prepare_ubi()` 执行 `ubirmvol` 前先卸载已挂载的 `$root_ubivol` 与 `$data_ubivol`，防止 USB Extroot 场景下内部 NAND `rootfs_data` 占用导致 `ubimkvol` 失败

## 编译

进入仓库的 **Actions** 页面，选择
**Build TL-7DR7299 closed-source Wi-Fi firmware**，点击 **Run workflow**。
编译成功后，固件同时出现在该次任务的 Artifacts 和 Releases 中。

Tailscale 使用 Go `1.27.5` 从上游 `v1.106.7` 源码交叉编译，下载源码后
校验固定的 SHA-256，并通过 QEMU 检查 ARM64 客户端与守护进程版本。
两个入口共用一个静态程序，直接编入 SquashFS，由固件文件系统压缩，
无需在可写分区额外安装新版。原固件的 Go 软件源和其他设备配置不变。
产物中的 `tailscale-build-info.txt` 记录源码、编译器和程序校验值。

构建禁用 Ruby YJIT，保留 OpenClash 所需的 Ruby/YAML 功能，避免为
不支持的跨架构 JIT 额外从源码编译 Rust/LLVM。编译完成的软件包会
自动清理中间目录，以降低 GitHub Actions 构建机的磁盘占用。

## 刷写提示

正常升级只使用文件名包含
`tplink_tl-7dr7299-v1-squashfs-sysupgrade.itb` 的系统固件。
不要把 `preloader.bin`、`bl31-uboot.fip` 或其他机型文件当成系统固件上传。

刷写第三方固件存在变砖风险。升级前请备份配置与关键分区，并确保设备已有可用的
TL-7DR7299 第三方 U-Boot/恢复方式。
