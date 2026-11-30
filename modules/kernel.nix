# 内核：latest = 最新稳定内核，lts = nixpkgs 默认的 LTS 内核。
{
  config,
  lib,
  pkgs,
  ...
}:

let
  lts = config.akaere.live.kernel == "lts";
in
{
  boot.kernelPackages = if lts then pkgs.linuxPackages else pkgs.linuxPackages_latest;

  # ZFS 模块经常跟不上最新内核，只在 LTS 启动项里提供（与 nixpkgs 的 new-kernel-no-zfs 安装盘同理）。
  boot.supportedFilesystems.zfs = lib.mkForce lts;
  # Live 系统的根不在 ZFS 上，不需要强制导入。
  boot.zfs.forceImportRoot = false;
}
