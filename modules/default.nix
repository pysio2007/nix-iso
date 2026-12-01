# Live 系统入口：所有启动项共用，启动项之间只差 akaere.live.{kernel,gpu,desktop}。
{ lib, ... }:

{
  imports = [
    ./live.nix
    ./locale.nix
    ./copytoram.nix
    ./packages.nix
    ./extra-packages.nix
    ./tty.nix
    ./banner.nix
    ./xmtr.nix
    ./shell
    ./kernel.nix
    ./xfce.nix
    ./gpu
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
      ];
      description = "console = 纯终端；xfce = 自动登录 XFCE 桌面。";
    };
  };
}
