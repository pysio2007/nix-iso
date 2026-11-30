# GPU 启动项（amd / nvidia / intel）共有的图形与计算工具；generic 启动项只有内核驱动与 Mesa。
{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./amd.nix
    ./nvidia.nix
    ./intel.nix
  ];

  config = lib.mkIf (config.akaere.live.gpu != "generic") {
    hardware.graphics = {
      enable = true;
      # Mesa rusticl OpenCL（需 RUSTICL_ENABLE=<驱动名> 启用）
      extraPackages = [ pkgs.mesa.opencl ];
    };

    environment.systemPackages = with pkgs; [
      nvtopPackages.full
      mesa-demos
      vulkan-tools
      memtest_vulkan
      clinfo
      clpeak
      ocl-icd
      libva-utils
      vdpauinfo
      xmrig
    ];
  };
}
