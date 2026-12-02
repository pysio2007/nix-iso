# Clonezilla（ocs-sr、clonezilla 等）及其依赖的 DRBL 脚本库。
# 两者都按 FHS 写死了 /usr/share/drbl、/usr/share/clonezilla：这里改成 store 路径；
# 配置文件仍在 /etc/drbl，由 ../modules/clonezilla.nix 提供。
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  makeWrapper,
  xxd,
  perl,
  bash,
  # 运行时调用的工具
  bc,
  bzip2,
  cifs-utils,
  coreutils,
  cryptsetup,
  dialog,
  dosfstools,
  e2fsprogs,
  efibootmgr,
  file,
  findutils,
  gawk,
  gnugrep,
  gnused,
  gnutar,
  gptfdisk,
  gzip,
  jq,
  kmod,
  lbzip2,
  lrzip,
  lvm2,
  lzop,
  mdadm,
  nettools,
  ntfs3g,
  parted,
  partclone,
  ncurses,
  xxhash,
  liburcu,
  zlib,
  partimage,
  pbzip2,
  pigz,
  pixz,
  procps,
  python3,
  screen,
  sshfs,
  systemd,
  util-linux,
  which,
  xz,
  zstd,
  libxslt,
  docbook_xsl,
}:

let
  # Clonezilla 5.21 默认用 XXH128 校验（partclone -a3）并带 -N（ncurses 进度界面）：
  # nixpkgs 的 partclone 0.3.38 两者都不支持，换成新版并启用 ncursesw。
  partcloneNcurses = partclone.overrideAttrs (old: rec {
    version = "0.3.55";
    src = fetchFromGitHub {
      owner = "Thomas-Tsai";
      repo = "partclone";
      rev = version;
      hash = "sha256-5NGYE2V9+IOlz5+pIicGzBSL3mDcigYJTZCKLYb1VgY=";
    };
    configureFlags = old.configureFlags ++ [ "--enable-ncursesw" ];
    # 部分手册页要用 xsltproc 从 XML 生成；样式表默认从网上下载，改为本地 docbook-xsl。
    nativeBuildInputs = old.nativeBuildInputs ++ [ libxslt ];
    makeFlags = [
      "MAN_STYLESHEET=${docbook_xsl}/share/xml/docbook-xsl/manpages/docbook.xsl"
    ];
    buildInputs = old.buildInputs ++ [
      ncurses
      xxhash
      liburcu
      zlib
      zstd
    ];
  });

  drbl = fetchFromGitHub {
    owner = "stevenshiau";
    repo = "drbl";
    rev = "v5.11.27";
    hash = "sha256-USRzYdfzL4SJ6vvBaPoLJxe7tp+PwH6rTetUjFBYh8c=";
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "clonezilla";
  version = "5.21.11";

  src = fetchFromGitHub {
    owner = "stevenshiau";
    repo = "clonezilla";
    rev = "v${finalAttrs.version}";
    hash = "sha256-Uk3YJ/A9v6kXCiiPlUtOqQVXgMQZGH4+y7K5rccETEY=";
  };

  nativeBuildInputs = [
    makeWrapper
    perl
    xxd
  ];
  buildInputs = [
    bash
    perl
  ];

  buildPhase = ''
    runHook preBuild
    cp -r ${drbl} drbl
    chmod -R u+w drbl
    make -C drbl
    make
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    make -C drbl install DESTDIR=$PWD/root
    make install DESTDIR=$PWD/root
    mkdir -p $out/bin $out/share
    cp -a root/usr/sbin/. root/usr/bin/. $out/bin/
    cp -a root/usr/share/{drbl,clonezilla,man} $out/share/
    cp -a root/etc $out/etc
    rm -f $out/bin/Makefile

    for f in $(grep -rlI -e /usr/share/drbl -e /usr/share/clonezilla $out/bin $out/share/drbl $out/etc); do
      sed -i -e "s#/usr/share/drbl#$out/share/drbl#g" -e "s#/usr/share/clonezilla#$out/share/clonezilla#g" "$f"
    done
    patchShebangs $out/bin $out/share/drbl

    for f in $out/bin/*; do
      wrapProgram "$f" --prefix PATH : ${
        lib.makeBinPath [
          bc
          bzip2
          cifs-utils
          coreutils
          cryptsetup
          dialog
          dosfstools
          e2fsprogs
          efibootmgr
          file
          findutils
          gawk
          gnugrep
          gnused
          gnutar
          gptfdisk
          gzip
          jq
          kmod
          lbzip2
          lrzip
          lvm2
          lzop
          mdadm
          nettools
          ntfs3g
          parted
          partcloneNcurses
          partimage
          pbzip2
          perl
          pigz
          pixz
          procps
          python3
          screen
          sshfs
          systemd
          util-linux
          which
          xz
          zstd
        ]
      }:$out/bin
    done
    runHook postInstall
  '';

  passthru.partclone = partcloneNcurses;

  meta = {
    description = "Partition and disk imaging/cloning program";
    homepage = "https://clonezilla.org";
    license = lib.licenses.gpl2Only;
    mainProgram = "clonezilla";
    platforms = lib.platforms.linux;
  };
})
