# Live 环境基础：从 ISO 启动（iso-image.nix 提供挂载 / copytoram / Nix 数据库注册）、
# 账户、自动登录、网络与常驻服务。
{
  inputs,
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
    inputs.bootvine.nixosModules.default
  ];

  # 开机时在控制台上显示 systemd 任务的依赖树（initrd 与 stage 2）；需要 systemd initrd（26.05 默认）。
  services.bootvine.enable = true;

  # ISO 卷标：initrd 按它找启动介质，../iso 也从这里读取，所有启动项必须一致。
  isoImage.volumeID = "AKAERE_NIXOS_LIVE";
  # 不使用 iso-image.nix 自带的 syslinux / GRUB EFI 引导。
  isoImage.makeBiosBootable = false;
  isoImage.makeEfiBootable = false;

  hardware.enableAllHardware = true;
  hardware.enableAllFirmware = true;

  networking.hostName = "akaere-live";
  networking.networkmanager.enable = true;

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
    memoryPercent = 100;
  };

  # 虚拟机（Hyper-V 驱动由 enableAllHardware 提供、按需自动加载；hypervGuest 会在 initrd 里强制加载，
  # 非 Hyper-V 机器上每次开机都报错，因此不开启）
  services.qemuGuest.enable = true;
  virtualisation.vmware.guest.enable = true;

  # 复制到内存：开机后只用得到 nix-store.squashfs，只复制它（/boot 里十几个内核与 initrd 不占内存）。
  # nixpkgs 自带的脚本复制整个 ISO，tmpfs 大小又正好等于设备大小，会因页面对齐的开销写满。
  boot.initrd.systemd.services.copytoram.script = lib.mkForce ''
    mkdir -p /tmp-iso
    mount --bind --make-private /sysroot/iso /tmp-iso
    umount /sysroot/iso
    size=$(stat -c %s /tmp-iso/nix-store.squashfs)
    mount -t tmpfs -o size=$((size + 16 * 1024 * 1024)) tmpfs /sysroot/iso
    cp /tmp-iso/nix-store.squashfs /sysroot/iso/
    umount /tmp-iso
    rm -r /tmp-iso
  '';

  services.fwupd.enable = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # 不让 systemd-pstore 把固件里的崩溃记录搬进（不持久的）/var 后删掉。
  environment.etc."systemd/pstore.conf".text = ''
    [PStore]
    Unlink=no
  '';

  # 运行厂商提供的预编译二进制（固件工具、测试程序等）。
  programs.nix-ld.enable = true;

  system.stateVersion = "26.05";
}
