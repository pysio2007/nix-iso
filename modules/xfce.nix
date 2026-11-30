# XFCE 桌面启动项：LightDM 自动登录 live。
{
  config,
  lib,
  pkgs,
  ...
}:

lib.mkIf (config.akaere.live.desktop == "xfce") {
  services.xserver = {
    enable = true;
    desktopManager.xfce.enable = true;
  };
  services.displayManager = {
    defaultSession = "xfce";
    autoLogin = {
      enable = true;
      user = "live";
    };
  };

  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
  };

  programs.firefox.enable = true;
  programs.nm-applet.enable = true;

  environment.systemPackages = with pkgs; [
    gparted
    pavucontrol
    xfce4-pulseaudio-plugin
    xfce4-whiskermenu-plugin
  ];

  # 字体取自 /etc/nixos 的 modules/desktop/fonts.nix；终端用 Nerd Font 才能显示 starship 图标。
  fonts = {
    packages = with pkgs; [
      wqy_zenhei
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
      jetbrains-mono
      nerd-fonts.jetbrains-mono
    ];

    fontconfig.defaultFonts = {
      serif = [
        "Noto Sans Mono CJK SC"
        "WenQuanYi Zen Hei"
      ];
      sansSerif = [
        "Noto Sans Mono CJK SC"
        "WenQuanYi Zen Hei"
      ];
      monospace = [
        "Noto Sans Mono CJK SC"
        "WenQuanYi Zen Hei"
      ];
      emoji = [ "Noto Color Emoji" ];
    };
  };

  # xfce4-terminal 的系统默认设置（xfconf 读取 /etc/xdg）。
  environment.etc."xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-terminal.xml".text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <channel name="xfce4-terminal" version="1.0">
      <property name="font-use-system" type="bool" value="false"/>
      <property name="font-name" type="string" value="JetBrainsMono Nerd Font Mono 11"/>
    </channel>
  '';
}
