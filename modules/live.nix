# Live 环境基础（所有启动项共用，含最小镜像）：从 ISO 启动（iso-image.nix 提供挂载 / copytoram /
# Nix 数据库注册）、账户、自动登录、SSH、日志与 zram。
{
  config,
  lib,
  modulesPath,
  ...
}:

{
  imports = [
    # 只用它的启动期挂载逻辑；ISO 本身由 ../iso 打包（GRUB 同时负责 BIOS 与 UEFI）。
    "${modulesPath}/installer/cd-dvd/iso-image.nix"
    "${modulesPath}/profiles/base.nix"
    "${modulesPath}/installer/scan/not-detected.nix"
  ];

  # ISO 卷标：initrd 按它找启动介质，../iso 也从这里读取，所有启动项必须一致。
  isoImage.volumeID = "AKAERE_NIXOS_LIVE";
  # 不使用 iso-image.nix 自带的 syslinux / GRUB EFI 引导。
  isoImage.makeBiosBootable = false;
  isoImage.makeEfiBootable = false;

  hardware.enableAllHardware = true;
  hardware.enableAllFirmware = true;

  networking.hostName = "akaere-live";

  # 账户：live / live（免密 sudo），root 空密码。
  users.users.live = {
    isNormalUser = true;
    uid = 1000;
    description = "Live user";
    initialPassword = "live";
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "render"
      "dialout"
    ];
  };
  users.users.root.initialHashedPassword = "";
  security.sudo.wheelNeedsPassword = false;
  nix.settings.trusted-users = [
    "root"
    "live"
  ];

  # 所有 tty 与串口控制台自动登录 live。
  services.getty = {
    autologinUser = "live";
    greetingLine = ''Akaere's NixOS Live CD (\l)'';
    helpLine = lib.mkForce "";
  };

  # SSH：live/live 可直接登录；root 设置密码后也可登录。
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "yes";
      PasswordAuthentication = true;
    };
  };

  # 日志只放内存；挂起/休眠键与合盖不做任何动作。
  services.journald.storage = "volatile";
  services.logind.settings.Login = {
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  # Live 系统的可写层都在 tmpfs 里；zram 让它们在内存紧张时被压缩换出。
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = lib.mkDefault 100;
  };

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # 开机时登记进 Nix 数据库（tmpfs 上）的只有当前启动项的闭包，而不是 ISO 里全部系统：
  # 数据库更小、开机更快。复制到内存时 /iso 已清空，squashfs 的位置上本来就只有这一份清单。
  systemd.services.register-nix-paths.script = lib.mkForce ''
    registration=/iso/boot/closures/$(basename "$(readlink -f /run/current-system)")/registration
    [ -e "$registration" ] || registration=/nix/store/nix-path-registration
    ${lib.getExe' config.nix.package.out "nix-store"} --load-db < "$registration"

    # nixos-rebuild also requires a "system" profile and an /etc/NIXOS tag.
    touch /etc/NIXOS
    ${lib.getExe' config.nix.package.out "nix-env"} -p /nix/var/nix/profiles/system --set /run/current-system
  '';

  # 不让 systemd-pstore 把固件里的崩溃记录搬进（不持久的）/var 后删掉。
  environment.etc."systemd/pstore.conf".text = ''
    [PStore]
    Unlink=no
  '';

  system.stateVersion = "26.05";
}
