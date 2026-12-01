# 所有启动项共用的部分；flake 再按启动项加入 ./full.nix（完整版）或 ./minimal.nix（最小镜像）。
# 启动项之间只差 akaere.live.{kernel,gpu,desktop}。
{ lib, ... }:

{
  imports = [
    ./live.nix
    ./locale.nix
    ./banner.nix
    ./kernel.nix
  ];

  options.akaere.live = {
    kernel = lib.mkOption {
      type = lib.types.enum [
        "latest"
        "lts"
      ];
      description = "latest = linuxPackages_latest；lts = nixpkgs 默认的 LTS 内核（linuxPackages）。";
    };
    gpu = lib.mkOption {
      type = lib.types.enum [
        "generic"
        "amd"
        "nvidia"
        "intel"
      ];
      description = "GPU 驱动与计算栈；generic 只有内核自带驱动与 Mesa。";
    };
    desktop = lib.mkOption {
      type = lib.types.enum [
        "console"
        "xfce"
        "minimal"
      ];
      description = "console = 纯终端；xfce = 自动登录 XFCE 桌面；minimal = 给小内存机器的最小镜像（见 ./minimal.nix）。";
    };
  };
}
