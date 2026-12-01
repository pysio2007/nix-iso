{
  description = "Akaere's NixOS Live CD";

  inputs = {
    # 最新稳定版 NixOS
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # catppuccin 主题；release-* 分支对应 NixOS 稳定版。
    catppuccin = {
      url = "github:catppuccin/nix/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # xmtr 网络诊断工具
    xmtr = {
      url = "github:Alice39s/xmtr";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # bootvine：开机时在控制台上实时显示 systemd 任务的依赖树
    bootvine = {
      url = "git+https://codeberg.org/wvhulle/bootvine";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # lilithya-netboot：约 7 MB 的网络安装启动器（GRUB 的 Network install 子菜单）。
    # 保持它自己的 nixpkgs：它的精简内核配置按那一版内核校验。
    net-boot.url = "git+https://git.pysio.online/pysio/net-boot";
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      inherit (nixpkgs) lib;
      system = "x86_64-linux";

      # 所有启动项共用同一个 nixpkgs 实例，避免每个系统各自求值一遍 nixpkgs。
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # 每个启动项是一个独立的 NixOS 系统，彼此只差这三个维度；
      # 复制到内存（copytoram）只是内核参数，不单独成系统。
      # 完整版是内核 × GPU × 桌面的全部组合，另加一个给小内存机器的最小镜像（LTS 内核、通用驱动）。
      variants =
        lib.cartesianProduct {
          kernel = [
            "latest"
            "lts"
          ];
          gpu = [
            "generic"
            "amd"
            "nvidia"
            "intel"
          ];
          desktop = [
            "console"
            "xfce"
          ];
        }
        ++ [
          {
            kernel = "lts";
            gpu = "generic";
            desktop = "minimal";
          }
        ];

      mkSystem =
        variant:
        lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [
            { nixpkgs.pkgs = pkgs; }
            { akaere.live = variant; }
            ./modules
            (if variant.desktop == "minimal" then ./modules/minimal.nix else ./modules/full.nix)
          ];
        };

      # 名称形如 latest-nvidia-xfce，与 GRUB 菜单项的 id 一致。
      systems = lib.listToAttrs (
        map (v: lib.nameValuePair "${v.kernel}-${v.gpu}-${v.desktop}" (mkSystem v)) variants
      );
    in
    {
      nixosConfigurations = systems;

      packages.${system} = rec {
        iso = pkgs.callPackage ./iso {
          inherit nixpkgs systems;
          netboot = {
            kernel = "${inputs.net-boot.packages.${system}.x86_64-kernel}/vmlinuz";
            initrd = "${inputs.net-boot.packages.${system}.x86_64-initrd}/initrd";
          };
          buildDate = lib.substring 0 8 (self.lastModifiedDate or "19700101");
          revision = self.shortRev or self.dirtyShortRev or "dirty";
          inputRevisions = lib.mapAttrs (_: input: {
            rev = input.shortRev or "-";
            date =
              let
                d = input.lastModifiedDate or "";
              in
              if d == "" then "-" else "${lib.substring 0 4 d}-${lib.substring 4 2 d}-${lib.substring 6 2 d}";
          }) (removeAttrs inputs [ "self" ]);
        };
        default = iso;

        # QEMU 启动测试：nix run .#boot-test -- result/iso/<iso> [用例名 ...]
        boot-test = pkgs.writeShellApplication {
          name = "boot-test";
          runtimeInputs = [
            pkgs.qemu_kvm
            pkgs.python3
          ];
          text = ''
            export OVMF=${pkgs.OVMF.fd}/FV/OVMF.fd
            exec python3 -u ${./tests/boot-test.py} "$@"
          '';
        };
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
