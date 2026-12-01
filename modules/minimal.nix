# 最小镜像：给 512 MB 及以下内存的老机器、小 VPS 用的救援 / 运维启动项。
# 只在 ./default.nix 的公共部分（账户、SSH、横幅、救援工具）之上做减法：
# 没有 Home Manager、kmscon、bootvine、NetworkManager，initrd 精简并用 xz 极限压缩，
# Nix 数据库只登记本启动项的闭包。终端是普通 bash。
{ lib, pkgs, ... }:

{
  # 网络：systemd-networkd（所有有线网卡自动 DHCP）+ iwd（无线，用 iwctl 连接），
  # 两者常驻内存合计不到 NetworkManager 的一半。
  networking.useNetworkd = true;
  networking.useDHCP = true;
  networking.wireless.iwd.enable = true;
  # 没有网线时不让开机等待网络
  systemd.network.wait-online.enable = false;

  # sshd 平时不常驻，有连接时由 socket 拉起。
  services.openssh.startWhenNeeded = true;

  # 日志最多占 16 MB 内存
  services.journald.extraConfig = "RuntimeMaxUse=16M";

  # ZFS 的守护进程与 ARC 都很吃内存，最小镜像不带。
  boot.supportedFilesystems.zfs = lib.mkOverride 10 false;

  # initrd：去掉用不到的 TPM2、LVM 支持，用 xz 最高压缩级别（解压时内核按块处理，字典不超过 1 MiB）。
  boot.initrd.systemd.tpm2.enable = false;
  boot.initrd.services.lvm.enable = false;
  boot.initrd.compressor = "xz";
  boot.initrd.compressorArgs = [
    "--check=crc32"
    "--lzma2=preset=9e,dict=1MiB"
  ];

  # 内存紧张时更积极地把 tmpfs 与匿名页压缩进 zram。
  zramSwap.memoryPercent = 150;
  boot.kernel.sysctl."vm.swappiness" = 180;

  documentation.enable = false;
  fonts.fontconfig.enable = false;

  # 公共部分已有 base.nix 的救援工具（parted、gdisk、testdisk、ddrescue、cryptsetup、smartmontools、
  # nvme-cli、tcpdump、socat、vim 等），这里只补几样常用的小工具。
  environment.systemPackages = with pkgs; [
    htop
    tmux
    ethtool
    wget
    pv
    lm_sensors
  ];
}
