# Intel：i915 / xe（内核自带）+ Level Zero / OpenCL 计算运行时 + VA-API 媒体驱动。
{
  config,
  lib,
  pkgs,
  ...
}:

lib.mkIf (config.akaere.live.gpu == "intel") {
  hardware.graphics.extraPackages = with pkgs; [
    intel-compute-runtime
    intel-media-driver
    vpl-gpu-rt
  ];

  environment.systemPackages = [ pkgs.intel-gpu-tools ];
}
