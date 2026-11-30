# live 与 root 共用的 Home Manager 配置。
{ inputs, pkgs, ... }:

{
  imports = [
    inputs.catppuccin.homeModules.catppuccin
    ./starship.nix
  ];

  home.packages = with pkgs; [
    grc # 通用着色器，用于为命令输出着色
    fd # fzf.fish 文件搜索
    bat # fzf.fish 文件预览
  ];

  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set fish_greeting # 禁用欢迎语
    '';
    plugins = [
      # grc：为命令输出着色
      {
        name = "grc";
        src = pkgs.fishPlugins.grc.src;
      }
      # fzf.fish：Ctrl+R 历史、Ctrl+Alt+F 文件、Ctrl+Alt+L git log、
      # Ctrl+Alt+S git status、Ctrl+Alt+P 进程、Ctrl+V 变量
      {
        name = "fzf-fish";
        src = pkgs.fishPlugins.fzf-fish.src;
      }
    ];
  };

  # 按键绑定交给 fzf.fish，关闭 fzf 自带的 fish 绑定以免冲突。
  programs.fzf = {
    enable = true;
    enableFishIntegration = false;
  };

  # tmux：前缀键由 Ctrl+B 改为 Ctrl+A；启用鼠标（滚轮滚动回看、点击切换窗格）。
  programs.tmux = {
    enable = true;
    prefix = "C-a";
    mouse = true;
  };

  # Catppuccin 主题：只对下面显式开启的程序生效（release-26.05 没有 autoEnable，
  # 总开关 enable 会默认开启所有已启用程序的主题，因此保持关闭）。
  catppuccin = {
    flavor = "macchiato";
    fish.enable = true;
    fzf.enable = true;
    tmux.enable = true;
  };

  home.stateVersion = "26.05";
}
