# 所有启动项共有的软件包。
{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    # 硬件信息与固件
    dmidecode
    pciutils
    usbutils
    hwdata
    lm_sensors
    mstflint
    ipmitool

    # 磁盘与文件系统
    xfsprogs
    btrfs-progs
    ntfs3g
    exfatprogs
    smartmontools
    storcli
    hdparm
    nvme-cli
    partclone
    cryptsetup
    pv

    # 压力测试与跑分
    s-tui
    stress
    sysbench
    memtester
    (callPackage ../pkgs/mbw.nix { })
    stressapptest
    y-cruncher
    fio

    # 终端与监控
    fastfetch
    zellij
    carapace
    btop
    htop
    procps

    # 编辑器
    neovim
    vim
    nano

    # 网络
    curl
    wget
    nmap
    ethtool
    iperf3
    nexttrace
    traceroute
    dnsutils # dig、nslookup
    dufs

    # 压缩与归档
    zip
    unzip
    _7zz
    zstd

    # 杂项
    git
    jq
    tree
    gnupg
    ffmpeg
  ];

  environment.variables.EDITOR = "vim";
}
