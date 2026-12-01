# 构建报告中求值期就能确定的部分：关键组件版本、flake 输入版本、各启动项的软件包版本。
# 结果放在 ISO 根目录（versions.md、packages.md）与构建产物的 report/ 下，CI 汇总到运行摘要里。
{
  lib,
  writeText,
  systems,
  inputRevisions,
}:

let
  names = lib.attrNames systems;
  cfg = name: systems.${name}.config;
  base = cfg "latest-generic-console";
  pkgs = systems.latest-generic-console.pkgs;

  # 启动项名称 <kernel>-<gpu>-<desktop> 拆成三个维度
  dimNames = [
    "kernel"
    "gpu"
    "desktop"
  ];
  meta =
    name: lib.listToAttrs (lib.zipListsWith lib.nameValuePair dimNames (lib.splitString "-" name));
  dimValues = dim: lib.unique (map (n: (meta n).${dim}) names);
  valueNames = {
    latest = "latest kernel";
    lts = "LTS kernel";
    generic = "generic GPU";
    amd = "AMD";
    nvidia = "NVIDIA";
    intel = "Intel";
    console = "Console";
    xfce = "XFCE";
  };

  # 一组启动项的简短描述：全部 → "all"；恰好是若干维度取值的组合 → 如 "NVIDIA" 或 "XFCE · LTS kernel"。
  describe =
    set:
    let
      present = dim: lib.unique (map (n: (meta n).${dim}) set);
      product = lib.foldl' (acc: dim: acc * lib.length (present dim)) 1 dimNames;
      restricted = lib.filter (dim: lib.length (present dim) != lib.length (dimValues dim)) dimNames;
    in
    if lib.length set == lib.length names then
      "all"
    # 最小镜像只有一个系统，不按维度描述
    else if present "desktop" == [ "minimal" ] then
      "Minimal"
    else if product == lib.length set then
      lib.concatMapStringsSep " · " (
        dim: lib.concatMapStringsSep " / " (v: valueNames.${v} or v) (present dim)
      ) restricted
    else
      lib.concatStringsSep ", " set;

  pkgRecord =
    variant: p:
    let
      parsed = builtins.parseDrvName p.name;
    in
    {
      inherit variant;
      name = p.pname or parsed.name;
      version = p.version or parsed.version;
    };

  records = lib.concatMap (n: map (pkgRecord n) (cfg n).environment.systemPackages) names;
  grouped = lib.groupBy (r: "${r.name} ${r.version}") records;
  rows = lib.sort (a: b: if a.order != b.order then a.order < b.order else lib.toLower a.name < lib.toLower b.name) (
    lib.mapAttrsToList (
      _: rs:
      let
        entries = describe (lib.unique (map (r: r.variant) rs));
      in
      {
        inherit (lib.head rs) name version;
        inherit entries;
        order = if entries == "all" then "" else entries;
      }
    ) grouped
  );

  table =
    header: lines:
    lib.concatStringsSep "\n" (
      [
        "| ${lib.concatStringsSep " | " header} |"
        "|${lib.concatMapStrings (_: " --- |") header}"
      ]
      ++ map (cols: "| ${lib.concatStringsSep " | " cols} |") lines
    );

  keyVersions = [
    [ "NixOS" base.system.nixos.label ]
    [ "Linux (latest)" (cfg "latest-generic-console").boot.kernelPackages.kernel.version ]
    [ "Linux (LTS)" (cfg "lts-generic-console").boot.kernelPackages.kernel.version ]
    [ "linux-firmware" pkgs.linux-firmware.version ]
    [ "systemd" base.systemd.package.version ]
    [ "Nix" base.nix.package.version ]
    [ "Mesa" pkgs.mesa.version ]
    [ "NVIDIA driver" (cfg "latest-nvidia-console").hardware.nvidia.package.version ]
    [ "CUDA" pkgs.cudaPackages.cudatoolkit.version ]
    [ "ROCm" pkgs.rocmPackages.clr.version ]
    [ "XFCE" pkgs.xfce4-session.version ]
    [ "kmscon" base.services.kmscon.package.version ]
    [ "bootvine" base.services.bootvine.package.version ]
    [ "GRUB" pkgs.grub2.version ]
  ];
in
{
  versions = writeText "versions.md" ''
    ### Key versions

    ${table [ "Component" "Version" ] keyVersions}

    ### Flake inputs

    ${table [ "Input" "Revision" "Date" ] (
      lib.mapAttrsToList (name: i: [
        name
        "`${i.rev}`"
        i.date
      ]) inputRevisions
    )}
  '';

  packages = writeText "packages.md" ''
    ### Packages

    "Entries" lists the boot entries that include the package.

    ${table [ "Package" "Version" "Entries" ] (
      map (r: [
        r.name
        (if r.version == "" then "-" else r.version)
        r.entries
      ]) rows
    )}
  '';
}
