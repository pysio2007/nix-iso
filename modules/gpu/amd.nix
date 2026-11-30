# AMD：amdgpu（内核自带）+ ROCm（HIP 运行时、OpenCL）。
{
  config,
  lib,
  pkgs,
  ...
}:

lib.mkIf (config.akaere.live.gpu == "amd") {
  # ROCm OpenCL ICD
  hardware.amdgpu.opencl.enable = true;

  environment.systemPackages = with pkgs; [
    rocmPackages.clr
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
    amdgpu_top
  ];
}
