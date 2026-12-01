# 把所有启动项打包成一个 ISO：
# - 所有系统的闭包放进同一个 zstd 压缩的 squashfs（/nix-store.squashfs），相同的 store 路径只存一份；
# - 自建 GRUB 同时负责 BIOS（El Torito + U 盘 MBR）与 UEFI，两者共用 /boot/grub/grub.cfg。
{
  lib,
  callPackage,
  runCommand,
  writeText,
  replaceVars,
  grub2,
  grub2_efi,
  xorriso,
  mtools,
  dosfstools,
  libfaketime,
  imagemagick,
  dejavu_fonts,
  memtest86plus,
  edk2-uefi-shell,
  closureInfo,

  nixpkgs,
  # 启动项名称（<kernel>-<gpu>-<desktop>）→ nixosSystem
  systems,
  # lilithya-netboot 的 { kernel, initrd }（x86_64）
  netboot,
  buildDate,
  revision,
  # flake 输入名 → { rev, date }，写进构建报告
  inputRevisions,
}:

let
  cfg = name: systems.${name}.config;
  base = cfg "latest-generic-console";
  inherit (base.isoImage) volumeID;
  inherit (base.system.nixos) release codeName;
  kernelVersion = kernel: (cfg "${kernel}-generic-console").boot.kernelPackages.kernel.version;

  isoName = "akaere-nixos-live-${release}-${buildDate}-x86_64.iso";

  toplevels = map (s: s.config.system.build.toplevel) (lib.attrValues systems);

  closures = lib.mapAttrs (
    _: s: closureInfo { rootPaths = [ s.config.system.build.toplevel ]; }
  ) systems;

  report = callPackage ./report.nix { inherit systems inputRevisions; };

  # GRUB 靠这个文件找到本 ISO 所在的设备；名字随系统内容变化，同时插着别的 Live U 盘也不会认错。
  markerFile = "/boot/grub/akaere-${
    builtins.substring 0 16 (
      builtins.hashString "sha256" (builtins.unsafeDiscardStringContext (toString toplevels))
    )
  }";

  # 内核与 initrd 按 store 路径放到 ISO 的 /boot 下，多个启动项共用的文件只放一份。
  bootFiles =
    name:
    let
      c = cfg name;
    in
    {
      kernel = "${c.boot.kernelPackages.kernel}/${c.system.boot.loader.kernelFile}";
      initrd = "${c.system.build.initialRamdisk}/${c.system.boot.loader.initrdFile}";
    };
  onIso = path: "/boot/${lib.removePrefix "${builtins.storeDir}/" path}";

  #
  # 启动菜单
  #

  entry =
    {
      title,
      name,
      params ? [ ],
      id ? null,
    }:
    let
      c = cfg name;
      files = bootFiles name;
    in
    ''
      menuentry "${title}" --class nixos${lib.optionalString (id != null) " --id ${id}"} {
        linux ${onIso files.kernel} init=${c.system.build.toplevel}/init ${toString (c.boot.kernelParams ++ params)}
        initrd ${onIso files.initrd}
      }
    '';

  submenu = title: body: ''
    submenu "${title}" --class submenu {
    ${body}
    }
  '';

  desktops = [
    {
      id = "console";
      title = "Console";
    }
    {
      id = "xfce";
      title = "XFCE Desktop";
    }
  ];

  gpus = [
    {
      id = "amd";
      title = "AMD";
      stack = "ROCm";
    }
    {
      id = "nvidia";
      title = "NVIDIA";
      stack = "CUDA";
    }
    {
      id = "intel";
      title = "Intel";
      stack = "oneAPI";
    }
  ];

  # Console 与 XFCE，各有「直接运行」与「复制到内存」两项。
  desktopEntries =
    {
      kernel,
      gpu,
      prefix,
    }:
    lib.concatMapStrings (
      desktop:
      let
        name = "${kernel}-${gpu}-${desktop.id}";
      in
      entry {
        inherit name;
        title = "${prefix}${desktop.title}";
        id = if name == "latest-generic-console" then "default" else null;
      }
      + entry {
        inherit name;
        title = "${prefix}${desktop.title} (copy to RAM)";
        params = [ "copytoram" ];
      }
    ) desktops;

  # 一个内核下的全部启动项：通用驱动在当前层（之后可插入 extra），三家 GPU 各一个子菜单。
  kernelEntries =
    {
      kernel,
      prefix,
      extra ? "",
    }:
    desktopEntries {
      inherit kernel prefix;
      gpu = "generic";
    }
    + extra
    + lib.concatMapStrings (
      gpu:
      submenu "${prefix}GPU: ${gpu.title} (${gpu.stack})  >" (desktopEntries {
        inherit kernel;
        gpu = gpu.id;
        prefix = "${prefix}${gpu.title} · ";
      })
    ) gpus;

  troubleshootingEntries = lib.concatMapStrings entry [
    {
      title = "Console · safe graphics (nomodeset)";
      name = "latest-generic-console";
      params = [ "nomodeset" ];
    }
    {
      title = "XFCE Desktop · safe graphics (nomodeset)";
      name = "latest-generic-xfce";
      params = [ "nomodeset" ];
    }
    {
      title = "Console · serial console (ttyS0, 115200)";
      name = "latest-generic-console";
      params = [
        "console=tty0"
        "console=ttyS0,115200n8"
      ];
    }
    {
      title = "Console · verbose boot";
      name = "latest-generic-console";
      params = [
        "debug"
        "systemd.log_level=debug"
        "systemd.show_status=true"
      ];
    }
  ];

  # lilithya-netboot：内核与 initrd 随 ISO 附带（离线可用，BIOS 与 UEFI 均可），
  # 参数与它自己的 ISO 一致（见 net-boot 的 nix/iso.nix）。
  # 它的精简内核只有 VGA 文本控制台与 EFI 帧缓冲：BIOS 下不能沿用 GRUB 的图形模式（gfxpayload=keep），
  # 因此切回文本模式（gfxpayload 在真正启动时才读取，放在最后一行，编辑器里第一条命令仍是 linux）。
  netbootEntries =
    lib.concatMapStrings
      (
        { title, args }:
        ''
          menuentry "${title}" --class netboot {
            linux /boot/netboot/vmlinuz quiet ${args}
            initrd /boot/netboot/initrd
            if [ "$grub_platform" = "pc" ]; then set gfxpayload=text; fi
          }
        ''
      )
      [
        {
          title = "lilithya-netboot";
          args = "";
        }
        {
          title = "lilithya-netboot · serial console (ttyS0, 115200)";
          args = "console=ttyS0,115200";
        }
        {
          title = "lilithya-netboot · serial console (ttyS1, 115200, IPMI SOL)";
          args = "console=ttyS1,115200";
        }
        {
          title = "lilithya-netboot · ASCII-only display";
          args = "lnb.ascii=1";
        }
      ];

  grubCfg = writeText "grub.cfg" ''
    set default=default
    set timeout=10
    set timeout_style=menu

    insmod all_video
    insmod gfxterm
    insmod gfxmenu
    insmod png
    set gfxmode=1920x1080,1600x900,1366x768,1280x800,1280x720,1024x768,auto
    set gfxpayload=keep
    export gfxpayload

    loadfont $prefix/fonts/dejavu-sans-16.pf2
    loadfont $prefix/fonts/dejavu-sans-20.pf2
    loadfont $prefix/fonts/dejavu-sans-bold-20.pf2
    loadfont $prefix/fonts/dejavu-sans-bold-32.pf2
    loadfont $prefix/fonts/dejavu-sans-mono-16.pf2

    if terminal_output gfxterm; then
      set theme=$prefix/theme/theme.txt
      export theme
    else
      set menu_color_normal=light-gray/black
      set menu_color_highlight=black/light-cyan
      export menu_color_normal
      export menu_color_highlight
    fi

    # 有串口时菜单同时输出到 ttyS0（115200）。
    if serial --unit=0 --speed=115200; then
      terminal_input --append serial
      terminal_output --append serial
    fi

    ${kernelEntries {
      kernel = "latest";
      prefix = "";
      # 最小镜像只有一个系统（LTS 内核），放在顶层；内存小，不提供复制到内存。
      extra = entry {
        title = "Minimal · low memory (256 MB RAM or more)";
        name = "lts-generic-minimal";
      };
    }}
    ${submenu "Linux ${kernelVersion "lts"} LTS kernel  >" (kernelEntries {
      kernel = "lts";
      prefix = "LTS · ";
    })}
    ${submenu "Network install (lilithya-netboot)  >" netbootEntries}
    ${submenu "Troubleshooting  >" troubleshootingEntries}

    menuentry "Memtest86+ (RAM test)" --class memtest {
      linux /boot/memtest.bin
    }
    if [ "$grub_platform" = "efi" ]; then
      menuentry "UEFI Shell" --class efi {
        chainloader /boot/efi/shellx64.efi
      }
      menuentry "UEFI Firmware Settings" --class efi {
        fwsetup
      }
    fi
    menuentry "Reboot" --class restart {
      reboot
    }
    menuentry "Shut down" --class shutdown {
      halt
    }

    # 按 T 切换到纯文本菜单（显卡不支持图形模式或用串口时）。
    hiddenentry "Text mode" --hotkey t {
      set theme=
      export theme
      terminal_output console
    }
  '';

  theme = replaceVars ./theme.txt {
    subtitle = "NixOS ${release} (${codeName})  ·  Linux ${kernelVersion "latest"}  ·  Linux ${kernelVersion "lts"} LTS  ·  ${buildDate} ${revision}";
  };

  # 启动前就要执行的配置：找到本 ISO，把 prefix 指向它的 /boot/grub。
  grubEmbedCfg = writeText "grub-embed.cfg" ''
    search --no-floppy --set=root --file ${markerFile}
    set prefix=($root)/boot/grub
  '';
  grubCoreModules = "iso9660 part_gpt part_msdos fat search search_fs_file configfile normal";

  grubTree =
    runCommand "akaere-grub"
      {
        nativeBuildInputs = [
          grub2
          imagemagick
          mtools
          dosfstools
          libfaketime
        ];
      }
      ''
        grub=$out/boot/grub
        mkdir -p $grub/i386-pc $grub/x86_64-efi $grub/fonts $grub/theme $out/EFI/BOOT
        touch $out${markerFile}

        # 模块按需从 ISO 加载，核心镜像里只放找到 ISO 所需的部分。
        cp ${grub2}/lib/grub/i386-pc/*.{mod,lst} $grub/i386-pc/
        cp ${grub2_efi}/lib/grub/x86_64-efi/*.{mod,lst} $grub/x86_64-efi/
        grub-mkimage -O i386-pc-eltorito -d ${grub2}/lib/grub/i386-pc -p /boot/grub \
          -c ${grubEmbedCfg} -o $grub/i386-pc/eltorito.img biosdisk ${grubCoreModules}
        ${grub2_efi}/bin/grub-mkimage -O x86_64-efi -d ${grub2_efi}/lib/grub/x86_64-efi -p /boot/grub \
          -c ${grubEmbedCfg} -o $out/EFI/BOOT/BOOTX64.EFI ${grubCoreModules}

        cp ${grubCfg} $grub/grub.cfg
        grub-script-check $grub/grub.cfg

        # 主题：字体与纯色方块（GRUB 的 styled box 由 9 张图拼成）。
        cp ${theme} $grub/theme/theme.txt
        fonts=${dejavu_fonts}/share/fonts/truetype
        grub-mkfont -s 16 -o $grub/fonts/dejavu-sans-16.pf2 $fonts/DejaVuSans.ttf
        grub-mkfont -s 20 -o $grub/fonts/dejavu-sans-20.pf2 $fonts/DejaVuSans.ttf
        grub-mkfont -s 20 -o $grub/fonts/dejavu-sans-bold-20.pf2 $fonts/DejaVuSans-Bold.ttf
        grub-mkfont -s 32 -o $grub/fonts/dejavu-sans-bold-32.pf2 $fonts/DejaVuSans-Bold.ttf
        grub-mkfont -s 16 -o $grub/fonts/dejavu-sans-mono-16.pf2 $fonts/DejaVuSansMono.ttf
        # GRUB 只认 8 位 RGB/RGBA 的 PNG；不加 PNG32: 时 ImageMagick 会把纯色图存成调色板格式。
        box() {
          for part in nw n ne w c e sw s se; do
            magick -size 1x1 "xc:$2" "PNG32:$grub/theme/$1_$part.png"
          done
        }
        box menu '#1e2030'
        box select '#8aadf4'
        box scrollbar_frame '#363a4f'
        box scrollbar_thumb '#8087a2'

        # UEFI 从 El Torito 里的 FAT 镜像启动（U 盘上它同时是一个 EFI 分区）。
        efi=$out/boot/efi.img
        size=$(( ($(du -s --block-size=1M --apparent-size $out/EFI | cut -f1) + 2) * 1024 * 1024 ))
        truncate --size=$size $efi
        mkfs.vfat --invariant -i 12345678 -n EFIBOOT $efi
        faketime "2000-01-01 00:00:00" mmd -i $efi ::/EFI ::/EFI/BOOT
        mcopy -pm -i $efi $out/EFI/BOOT/BOOTX64.EFI ::/EFI/BOOT/
        fsck.vfat -n $efi
      '';

  squashfs = callPackage "${nixpkgs}/nixos/lib/make-squashfs.nix" {
    fileName = "nix-store";
    storeContents = toplevels;
    # 实测（4 线程）：level 19 比 12 只小约 4%，却慢约 10 倍（CI 上约 27 分钟），所以用 12。
    comp = "zstd -Xcompression-level 12";
  };

  # ISO 内路径 = 源文件
  isoContents = [
    "boot/grub=${grubTree}/boot/grub"
    "boot/efi.img=${grubTree}/boot/efi.img"
    "EFI=${grubTree}/EFI"
    "boot/memtest.bin=${memtest86plus.efi}"
    "boot/efi/shellx64.efi=${edk2-uefi-shell.efi}"
    "boot/netboot/vmlinuz=${netboot.kernel}"
    "boot/netboot/initrd=${netboot.initrd}"
    "nix-store.squashfs=${squashfs}"
    "version.txt=${writeText "version.txt" "Akaere's NixOS Live CD ${release} ${buildDate} ${revision}\n"}"
    "versions.md=${report.versions}"
    "packages.md=${report.packages}"
  ]
  ++ lib.unique (
    lib.concatMap (
      name: map (path: "${lib.removePrefix "/" (onIso path)}=${path}") (lib.attrValues (bootFiles name))
    ) (lib.attrNames systems)
  )
  # 每个系统的闭包清单（store-paths、registration、total-nar-size），
  # 复制到内存时只复制当前启动项的闭包（见 ../modules/copytoram.nix）。
  ++ lib.unique (
    lib.mapAttrsToList (
      name: closure: "boot/closures/${baseNameOf (cfg name).system.build.toplevel}=${closure}"
    ) closures
  );
in
runCommand isoName
  {
    nativeBuildInputs = [ xorriso ];
    passthru = { inherit grubTree squashfs report; };
  }
  ''
    cat > pathlist <<'EOF'
    ${lib.concatStringsSep "\n" isoContents}
    EOF

    mkdir -p $out/iso
    xorriso -as mkisofs \
      -iso-level 3 -full-iso9660-filenames -rational-rock \
      -volid ${volumeID} \
      -appid "Akaere's NixOS Live CD" \
      -publisher "Akaere" \
      -eltorito-boot boot/grub/i386-pc/eltorito.img \
      -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
      -eltorito-catalog boot/grub/boot.cat \
      --grub2-mbr ${grub2}/lib/grub/i386-pc/boot_hybrid.img \
      --efi-boot boot/efi.img -efi-boot-part --efi-boot-image \
      --protective-msdos-label \
      -graft-points -path-list pathlist \
      --sort-weight 0 / --sort-weight 1 /boot \
      -output $out/iso/${isoName}

    # 构建报告：版本、软件包，以及每个启动项的大小（复制到内存时要读入的量）。
    mkdir -p $out/report
    cp ${report.versions} $out/report/versions.md
    cp ${report.packages} $out/report/packages.md
    mib() { echo $(( ($1 + 1048575) / 1048576 )); }
    {
      echo "### Image"
      echo
      echo "| Item | Size |"
      echo "| --- | --- |"
      echo "| ISO | $(mib $(stat -c %s $out/iso/${isoName})) MiB |"
      echo "| nix-store.squashfs (zstd) | $(mib $(stat -c %s ${squashfs})) MiB |"
      echo
      echo "### Boot entries"
      echo
      echo "Uncompressed closure size of each entry (what copy to RAM reads)."
      echo
      echo "| Entry | Closure | Store paths |"
      echo "| --- | --- | --- |"
      ${lib.concatStrings (
        lib.mapAttrsToList (name: closure: ''
          echo "| ${name} | $(mib $(cat ${closure}/total-nar-size)) MiB | $(wc -l < ${closure}/store-paths) |"
        '') closures
      )}
    } > $out/report/image.md
  ''
