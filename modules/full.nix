# 完整版启动项（Console / XFCE × 各 GPU × 两种内核）：在 ./default.nix 的公共部分之上
# 加入全部软件包、个性化终端、kmscon、bootvine、NetworkManager 等。最小镜像见 ./minimal.nix。
{ inputs, ... }:

{
  imports = [
    inputs.bootvine.nixosModules.default
    ./copytoram.nix
    ./packages.nix
    ./extra-packages.nix
    ./tty.nix
    ./shell
    ./xmtr.nix
    ./xfce.nix
    ./gpu
  ];

  # 开机时在控制台上显示 systemd 任务的依赖树（initrd 与 stage 2）；需要 systemd initrd（26.05 默认）。
  services.bootvine.enable = true;

  networking.networkmanager.enable = true;

  # 虚拟机（Hyper-V 驱动由 enableAllHardware 提供、按需自动加载；hypervGuest 会在 initrd 里强制加载，
  # 非 Hyper-V 机器上每次开机都报错，因此不开启）
  services.qemuGuest.enable = true;
  virtualisation.vmware.guest.enable = true;

  services.fwupd.enable = true;

  # 运行厂商提供的预编译二进制（固件工具、测试程序等）。
  programs.nix-ld.enable = true;
}
