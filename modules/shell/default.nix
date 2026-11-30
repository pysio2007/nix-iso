# 交互式 shell：fish 外观与插件 + starship 提示符 + tmux，live 与 root 共用 ./home.nix。
# 取自 /etc/nixos 的 modules/server/shell 与 users/pysio/home。
{ inputs, pkgs, ... }:

{
  imports = [ inputs.home-manager.nixosModules.home-manager ];

  programs.fish.enable = true;

  # 登录 shell 保持 bash，只在交互式会话中切换到 fish；
  # 通过 SSH 执行的非交互命令仍走 bash，不受 fish 语法影响。
  programs.bash.interactiveShellInit = ''
    if [[ $(${pkgs.procps}/bin/ps --no-header --pid=$PPID --format=comm) != "fish" && -z ''${BASH_EXECUTION_STRING} ]]
    then
      shopt -q login_shell && LOGIN_OPTION='--login' || LOGIN_OPTION=""
      exec ${pkgs.fish}/bin/fish $LOGIN_OPTION
    fi
  '';

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputs; };
    users.live = ./home.nix;
    users.root = ./home.nix;
  };
}
