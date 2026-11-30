# 登录横幅：NixOS 字符 Logo + Live CD 信息 + 硬件信息，登录后（tty 与 SSH）显示。
# 版式取自 /etc/nixos 的 modules/server/banner.nix。
#
# 横幅含运行时信息（CPU、内存、IP），无法在构建期写死，因此由激活脚本在开机时生成
# /run/motd，并在 NetworkManager 每次网络变化后重新生成（刷新 IP）。
{
  config,
  lib,
  pkgs,
  ...
}:

let
  live = config.akaere.live;
  kernel = config.boot.kernelPackages.kernel;

  esc = builtins.fromJSON ''"\u001b"'';
  color = {
    bold = "${esc}[1m";
    lightcyan = "${esc}[1;36m";
    lightblue = "${esc}[1;34m";
    reset = "${esc}[0m";
  };
  spaces = n: lib.concatStrings (lib.replicate n " ");
  padTo = width: s: s + spaces (width - lib.stringLength s);

  logo = [
    "  \\\\  \\\\ //"
    " ==\\\\__\\\\/ //"
    "   //   \\\\//"
    "==//     //=="
    " //\\\\___//"
    "// /\\\\  \\\\=="
    "  // \\\\  \\\\"
  ];

  gpuNames = {
    generic = "Generic (kernel drivers + Mesa)";
    amd = "AMD (ROCm)";
    nvidia = "NVIDIA (CUDA)";
    intel = "Intel (oneAPI / Level Zero)";
  };
  desktopNames = {
    console = "Console";
    xfce = "XFCE";
  };
  kernelNames = {
    latest = "Linux ${kernel.version}";
    lts = "Linux ${kernel.version} LTS";
  };

  row = name: value: "${color.lightcyan}${padTo 10 name}${color.reset}${value}";
  info = [
    "${color.bold}AKAERE'S NIXOS LIVE CD${color.reset}"
    "----------------------"
    (row "Edition" "${desktopNames.${live.desktop}} · ${gpuNames.${live.gpu}} · ${kernelNames.${live.kernel}}")
    (row "OS" "NixOS ${config.system.nixos.label} (${config.system.nixos.codeName})")
    (row "CPU" "@CPU@")
    (row "Memory" "@MEMORY@")
    (row "IPv4" "@IPV4@")
    (row "Login" "live / live (sudo without password), root has no password")
  ];

  # Logo 只含 ASCII，按最长行补齐空格；两列行数不同时用空行补齐。
  logoWidth = lib.foldl' lib.max 0 (map lib.stringLength logo);
  height = lib.max (lib.length logo) (lib.length info);
  fill = list: list ++ lib.replicate (height - lib.length list) "";
  template = pkgs.writeText "motd-template" (
    lib.concatStringsSep "\n" (
      lib.zipListsWith (
        l: i: "${color.lightblue}${padTo (logoWidth + 4) l}${color.reset}${i}"
      ) (fill logo) (fill info)
    )
  );

  # 生成 /run/motd；任何一步失败都只显示 unknown，不影响开机。
  renderScript = pkgs.writeShellScript "akaere-banner" ''
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.gawk
        pkgs.iproute2
      ]
    }
    cpu=$(awk -F': *' '/^model name/ { print $2; exit }' /proc/cpuinfo)
    cpu="''${cpu:-$(uname -m)} ($(nproc) cores)"
    memory=$(awk '/^MemTotal:/ { printf "%.1f GiB", $2 / 1048576 }' /proc/meminfo)
    ipv4=$(ip -4 -o addr show scope global 2>/dev/null | awk '{ sub(/\/.*/, "", $4); print $4 }' | paste -sd ' ')

    out=$(<${template})
    out=''${out//@CPU@/"$cpu"}
    out=''${out//@MEMORY@/"''${memory:-unknown}"}
    out=''${out//@IPV4@/"''${ipv4:-none}"}
    printf '\n%s\n\n' "$out" > /run/motd.tmp && mv /run/motd.tmp /run/motd
  '';
in
{
  # 登录后（tty 与 SSH）由 pam_motd 显示 /run/motd。
  users.motdFile = "/run/motd";

  system.activationScripts.akaere-banner = {
    deps = [ "specialfs" ];
    text = "${renderScript}";
  };

  networking.networkmanager.dispatcherScripts = [
    {
      source = pkgs.writeShellScript "akaere-banner-dispatch" ''
        case "$2" in
          up | down | dhcp4-change) exec ${renderScript} ;;
        esac
      '';
    }
  ];
}
