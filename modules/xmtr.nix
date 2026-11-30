# xmtr 网络诊断工具：探测需要 raw socket。
# 通过 security.wrappers 在 /run/wrappers/bin/xmtr 生成带 cap_net_raw 的包装器，
# 免 sudo 运行；仅 root 与 xmtr 组成员可执行。
{ inputs, pkgs, ... }:

let
  xmtr = inputs.xmtr.packages.${pkgs.stdenv.hostPlatform.system}.xmtr;
in
{
  users.groups.xmtr.members = [ "live" ];

  security.wrappers.xmtr = {
    source = "${xmtr}/bin/xmtr";
    owner = "root";
    group = "xmtr";
    permissions = "u+rx,g+x";
    capabilities = "cap_net_raw+ep";
  };
}
