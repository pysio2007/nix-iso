# MFT 的内核模块 mst_pci、mst_pciconf（`mst start` 加载），源码来自同一个发行包里的 DKMS 包。
{
  stdenv,
  libarchive,
  kernel,
  kernelModuleMakeFlags,
  nvidia-mft,
}:

stdenv.mkDerivation {
  pname = "nvidia-mft-kernel";
  version = "${nvidia-mft.version}-${kernel.version}";
  inherit (nvidia-mft) src;

  nativeBuildInputs = [ libarchive ] ++ kernel.moduleBuildDependencies;
  hardeningDisable = [
    "pic"
    "format"
  ];

  unpackPhase = ''
    runHook preUnpack
    tar xzf $src
    mkdir root
    bsdtar xOf mft-*/SDEBS/kernel-mft-dkms_*.deb 'data.tar*' | bsdtar xC root
    cd root/usr/src/kernel-mft-dkms-*
    runHook postUnpack
  '';

  buildPhase = ''
    runHook preBuild
    for dir in mst_backward_compatibility/mst_pci mst_backward_compatibility/mst_pciconf; do
      (cd $dir && make all \
        KSRC=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
        WITH_MAKE_PARAMS="${toString kernelModuleMakeFlags}")
    done
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 mst_backward_compatibility/*/*.ko -t $out/lib/modules/${kernel.modDirVersion}/extra
    runHook postInstall
  '';

  meta = nvidia-mft.meta // {
    description = "Kernel modules for NVIDIA (Mellanox) Firmware Tools";
  };
}
