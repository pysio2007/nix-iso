# NVIDIA（Mellanox）Firmware Tools：mlxconfig、flint、mlxlink、mst 等网卡/DPU 固件工具。
# 内核模块（mst_pci、mst_pciconf）在 ./kernel-module.nix；不加载模块时也能用 PCI 地址直接访问设备。
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  libarchive,
  kmod,
  pciutils,
  rdma-core,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "nvidia-mft";
  version = "4.36.0-147";

  src = fetchurl {
    url = "https://www.mellanox.com/downloads/MFT/mft-${finalAttrs.version}-x86_64-deb.tgz";
    hash = "sha256-ltMktnHOyjXpintHqlo2wc+xMAUcjLC1/VpHLiQK6q8=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    libarchive
  ];
  buildInputs = [
    stdenv.cc.cc.lib
    rdma-core
  ];

  # 发行包是 Debian 包：把 DEBS/ 里的用户态包解开到 root/
  unpackPhase = ''
    runHook preUnpack
    tar xzf $src
    mkdir root
    for deb in mft-*/DEBS/*.deb; do
      bsdtar xOf "$deb" 'data.tar*' | bsdtar xC root
    done
    runHook postUnpack
  '';

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib
    cp -a root/usr/{bin,lib64,share,include} $out/
    cp -a root/usr/lib/x86_64-linux-gnu/. $out/lib/
    cp -a root/etc $out/etc
    rm $out/bin/mft_uninstall.sh

    # 二进制从 /etc/mft/mft.conf 读取安装前缀（由 NixOS 模块放到 /etc/mft），脚本则写死了 /usr。
    substituteInPlace $out/etc/mft/mft.conf \
      --replace-fail "mft_prefix_location=/usr" "mft_prefix_location=$out" \
      --replace-fail "mft_lib_location=/usr/lib64" "mft_lib_location=$out/lib64"
    # 脚本会按自身文件名查找同名的 .py，不能用 wrapProgram 包装；
    # 其中的 Python 工具（mlxfwreset、mlxlink 等）从 PATH 找 python3，由 NixOS 模块装到系统里。
    for f in $out/bin/*; do
      if [ ! -L "$f" ] && head -c2 "$f" | grep -q '#!'; then
        sed -i \
          -e "s#/usr/lib64#$out/lib64#g" \
          -e "s#/usr/lib/mft#$out/lib64/mft#g" \
          -e "s#^mbindir=/usr/bin#mbindir=$out/bin#" \
          -e "s#/sbin/modprobe#${kmod}/bin/modprobe#g" \
          -e "s#/sbin/lsmod#${kmod}/bin/lsmod#g" \
          -e "s#/sbin/lspci#${pciutils}/bin/lspci#g" \
          -e "s#/sbin/setpci#${pciutils}/bin/setpci#g" \
          "$f"
      fi
    done
    patchShebangs $out/bin
    runHook postInstall
  '';

  meta = {
    description = "NVIDIA (Mellanox) Firmware Tools for network adapters and DPUs";
    homepage = "https://network.nvidia.com/products/adapter-software/firmware-tools/";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})
