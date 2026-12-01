# tty：kmscon 取代内核的位图控制台，用 TrueType 字体 Maple Mono NF CN 显示 Nerd Font 图标与中文，
# 支持真彩色。串口控制台不受影响，仍是 agetty。
{ pkgs, ... }:

let
  # 完整的 maple-mono.NF-CN 有 16 种字重（约 320 MB），终端只用得到常规、粗体与斜体。
  font = pkgs.runCommand "maple-mono-nf-cn-tty" { } ''
    mkdir -p $out/share/fonts/truetype
    cp ${pkgs.maple-mono.NF-CN}/share/fonts/truetype/MapleMono-NF-CN-{Regular,Bold,Italic,BoldItalic}.ttf \
      $out/share/fonts/truetype/
  '';
in
{
  services.kmscon = {
    enable = true;
    fonts = [
      {
        name = "Maple Mono NF CN";
        package = font;
      }
    ];
    # 键盘布局取自 services.xserver.xkb（默认 us）；不设置时 kmscon 会生成无效的 xkb 规则并退回内置键位。
    useXkbConfig = true;
  };

  # bootvine 的 kmscon 模式需要 kmscon 10 的 --oneshot，NixOS 26.05 的 kmscon 是 9.x：
  # 开机时它会占住 VT12 不退出，屏幕一直黑着。bootvine 仍在内核控制台上显示。
  services.bootvine.kmscon.enable = false;
}
