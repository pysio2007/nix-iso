# 登录横幅：NixOS 字符 Logo + Live CD 信息 + 服务器硬件信息，登录后（tty 与 SSH）显示。
# 版式取自 /etc/nixos 的 modules/server/banner.nix。
#
# 横幅里的硬件与网络信息只能在运行时读取：开机时（登录之前）由 akaere-banner.service 生成
# /run/motd，NetworkManager 每次网络变化后再生成一次（刷新 IP）。
{
  config,
  lib,
  pkgs,
  ...
}:

let
  live = config.akaere.live;
  kernel = config.boot.kernelPackages.kernel;

  gpuNames = {
    generic = "Generic (kernel drivers + Mesa)";
    amd = "AMD (ROCm)";
    nvidia = "NVIDIA (CUDA)";
    intel = "Intel (oneAPI / Level Zero)";
  };
  kernelName = "Linux ${kernel.version}${lib.optionalString (live.kernel == "lts") " LTS"}";
  edition =
    {
      console = "Console · ${gpuNames.${live.gpu}}";
      xfce = "XFCE · ${gpuNames.${live.gpu}}";
      minimal = "Minimal (low memory)";
    }
    .${live.desktop}
    + " · ${kernelName}";

  logo = pkgs.writeText "banner-logo" ''
      \\  \\ //
     ==\\__\\/ //
       //   \\//
    ==//     //==
     //\\___//
    // /\\  \\==
      // \\  \\
  '';

  renderScript = pkgs.writeShellScript "akaere-banner" ''
    PATH=${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          findutils
          gawk
          gnugrep
          gnused
          iproute2
          util-linux
          pciutils
          dmidecode
          ipmitool
          kmod
          systemd
        ]
      )
    }
    esc=$'\e'
    bold="$esc[1m" cyan="$esc[1;36m" blue="$esc[1;34m" reset="$esc[0m"

    # 等存储与网卡驱动加载完，磁盘和网卡列表才完整。
    udevadm settle --timeout=10 2>/dev/null

    dmi() { local v; v=$(cat "/sys/class/dmi/id/$1" 2>/dev/null); case "$v" in "" | *"To Be Filled"* | *"Default string"* | "Not Specified" | "System Product Name") ;; *) printf '%s' "$v" ;; esac; }

    rows=()
    row() { rows+=("$(printf '%s%-10s%s%s' "$cyan" "$1" "$reset" "$2")"); }
    # 一项有多行时，后续行不重复标签
    rows_of() { local label=$1 line; shift; while IFS= read -r line; do [ -n "$line" ] || continue; row "$label" "$line"; label=""; done <<<"$1"; }

    rows+=("''${bold}AKAERE'S NIXOS LIVE CD''${reset}" "----------------------")
    row Edition "${edition}"
    boot="from $(findmnt -no SOURCE /iso 2>/dev/null)"
    grep -qw copytoram /proc/cmdline && boot="copied to RAM"
    row OS "NixOS ${config.system.nixos.label} (${config.system.nixos.codeName}), $boot"

    # 主机：厂商、型号、序列号
    host="$(dmi sys_vendor) $(dmi product_name)"
    serial=$(dmi product_serial)
    [ -n "$serial" ] && host="$host (S/N $serial)"
    row Host "$(echo "$host" | xargs)"
    board="$(dmi board_vendor) $(dmi board_name)"
    [ -n "$(echo "$board" | xargs)" ] && row Board "$(echo "$board" | xargs)"
    mode=BIOS; [ -d /sys/firmware/efi ] && mode=UEFI
    row Firmware "$mode · $(dmi bios_vendor) $(dmi bios_version) ($(dmi bios_date))"

    # CPU：插槽数 × 型号，核心 / 线程
    model=$(awk -F': *' '/^model name/ { print $2; exit }' /proc/cpuinfo)
    sockets=$(lscpu -p=SOCKET 2>/dev/null | grep -v '^#' | sort -u | wc -l)
    cores=$(lscpu -p=CORE,SOCKET 2>/dev/null | grep -v '^#' | sort -u | wc -l)
    threads=$(nproc --all)
    row CPU "''${sockets:-1}x ''${model:-$(uname -m)} (''${cores:-?} cores / $threads threads)"

    # 内存：总量与内存条插槽占用
    memory=$(awk '/^MemTotal:/ { if ($2 < 1048576) printf "%d MiB", $2 / 1024; else printf "%.1f GiB", $2 / 1048576 }' /proc/meminfo)
    slots=$(dmidecode -t 17 2>/dev/null | awk '
      /^Memory Device/ { n++ }
      /^\tSize: [0-9]/ { used++; size[$2 " " $3]++ }
      END { if (n) { printf "%d/%d slots", used, n; for (s in size) printf ", %dx %s", size[s], s } }')
    row Memory "$memory''${slots:+ ($slots)}"

    rows_of GPU "$(lspci -i ${pkgs.hwdata}/share/hwdata/pci.ids -mm -d ::03xx 2>/dev/null | awk -F'"' '{ print $4 " " $6 }' | sed 's/ Corporation//; s/Advanced Micro Devices, Inc. \[AMD\/ATI\]/AMD/')"

    # 磁盘（不含 ram、loop、软驱、光驱、zram）
    rows_of Disks "$(lsblk -dno NAME,SIZE,TRAN,MODEL -e 1,2,7,11 2>/dev/null | grep -v "^zram")"

    # 网卡：状态、速率、MAC、IPv4
    nics=""
    for dev in /sys/class/net/*; do
      name=''${dev##*/}
      case "$name" in lo | veth* | docker* | virbr*) continue ;; esac
      [ -e "$dev/device" ] || continue
      state=$(cat "$dev/operstate" 2>/dev/null)
      speed=$(cat "$dev/speed" 2>/dev/null); [ "''${speed:--1}" -gt 0 ] 2>/dev/null && speed="''${speed}Mb/s" || speed=""
      addrs=$(ip -4 -o addr show dev "$name" scope global 2>/dev/null | awk '{ print $4 }' | paste -sd ' ')
      nics+="$(printf '%-10s %-5s %-10s %s %s' "$name" "$state" "$speed" "$(cat "$dev/address")" "$addrs")"$'\n'
    done
    rows_of Network "$nics"

    # BMC（只有服务器有 IPMI 设备时才查询）
    modprobe -q ipmi_devintf 2>/dev/null
    if [ -e /dev/ipmi0 ]; then
      bmc=$(timeout 5 ipmitool lan print 2>/dev/null | awk -F': *' '/^IP Address  / { ip = $2 } /^MAC Address/ { mac = $2 } END { if (ip) print ip " (" mac ")" }')
      [ -n "$bmc" ] && row BMC "$bmc"
    fi

    row Login "live / live (sudo without password), root has no password"
    ${lib.optionalString (live.desktop == "minimal") ''
      row Wi-Fi "iwctl station wlan0 connect <SSID> (wired networks use DHCP automatically)"
    ''}

    # Logo 与信息两列并排，行数不同时用空行补齐。
    mapfile -t logo < ${logo}
    n=$(( ''${#rows[@]} > ''${#logo[@]} ? ''${#rows[@]} : ''${#logo[@]} ))
    {
      echo
      for ((i = 0; i < n; i++)); do
        printf '%s%-17s%s%s\n' "$blue" "''${logo[i]:-}" "$reset" "''${rows[i]:-}"
      done
      echo
    } > /run/motd.tmp && mv /run/motd.tmp /run/motd
  '';
in
{
  # 登录后（tty 与 SSH）由 pam_motd 显示 /run/motd。
  users.motdFile = "/run/motd";

  systemd.services.akaere-banner = {
    description = "Render login banner (/run/motd)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udev-trigger.service" ];
    # 自动登录前生成好
    before = [ "systemd-user-sessions.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = renderScript;
    };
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
