# NVIDIA：官方开源内核模块（Turing 及更新的 GPU）+ CUDA。
# 更老的卡用 generic 启动项（nouveau）。
{
  config,
  lib,
  pkgs,
  ...
}:

lib.mkIf (config.akaere.live.gpu == "nvidia") {
  # 加入 videoDrivers 才会启用 NVIDIA 驱动；不会因此启动 X（console 启动项仍是纯终端）。
  # X 会按顺序尝试各驱动：NVIDIA 驱动起不来（不支持的老卡、没有 NVIDIA GPU）时退回 modesetting / fbdev。
  services.xserver.videoDrivers = [
    "nvidia"
    "modesetting"
    "fbdev"
  ];

  hardware.nvidia = {
    package = config.boot.kernelPackages.nvidiaPackages.production;
    open = true;
    # 无显示器时保持 GPU 初始化，计算任务不用每次冷启动驱动。
    nvidiaPersistenced = true;
  };

  environment.systemPackages = with pkgs; [
    cudaPackages.cudatoolkit
    # 只有 gpu-burn 需要以 CUDA 编译；全局开启 cudaSupport 会让大量软件包失去二进制缓存。
    (gpu-burn.override { config = pkgs.config // { cudaSupport = true; }; })
  ];
}
