# nixpkgs 里没有、由 ../pkgs 打包的工具。
{
  config,
  pkgs,
  ...
}:

let
  nvidia-mft = pkgs.callPackage ../pkgs/nvidia-mft { };
  clonezilla = pkgs.callPackage ../pkgs/clonezilla.nix { };
in
{
  environment.systemPackages = [
    (pkgs.callPackage ../pkgs/mbw.nix { })
    (pkgs.callPackage ../pkgs/intel-mlc.nix { })
    nvidia-mft
    clonezilla
    # 与 Clonezilla 用同一个 partclone（新版，带 XXH128 校验与 ncurses 进度界面）。
    clonezilla.partclone
    # MFT 的部分工具（mlxfwreset、mlxlink 等）是 Python 脚本，从 PATH 里找 python3。
    pkgs.python3
  ];

  # `mst start` 加载的 mst_pci / mst_pciconf，按当前启动项的内核编译。
  boot.extraModulePackages = [
    (config.boot.kernelPackages.callPackage ../pkgs/nvidia-mft/kernel-module.nix { inherit nvidia-mft; })
  ];

  # MFT 的二进制从 /etc/mft/mft.conf 读取安装位置；Clonezilla / DRBL 的配置在 /etc/drbl。
  environment.etc."mft".source = "${nvidia-mft}/etc/mft";
  environment.etc."drbl".source = "${clonezilla}/etc/drbl";

  # Clonezilla 的镜像仓库与日志目录。
  systemd.tmpfiles.rules = [
    "d /home/partimag 0755 root root -"
    "d /var/log/clonezilla 0755 root root -"
  ];
}
