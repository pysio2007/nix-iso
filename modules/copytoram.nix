# 复制到内存（内核参数 copytoram）：只复制当前启动项的系统闭包，而不是整个 ISO。
#
# ISO 的 /boot/closures/<系统目录名>/ 里有每个启动项的闭包清单（由 ../iso 生成）。
# initrd 里新建一个 zstd 压缩的 zram 盘（ext4），把清单里的 store 路径从 squashfs 复制进去，
# 直接挂到 /sysroot/nix/.ro-store 代替 squashfs，随后卸载启动介质，U 盘可以拔掉。
# 占用的内存约为该启动项闭包解压后大小的 1/3～1/2（取决于压缩率）。
{
  lib,
  pkgs,
  utils,
  ...
}:

let
  roStoreMount = "${utils.escapeSystemdPath "/sysroot/nix/.ro-store"}.mount";
in
{
  boot.initrd.availableKernelModules = [
    "zram"
    "ext4"
  ];

  # iso-image.nix 自带的 copytoram 服务：沿用它的触发条件与顺序，换掉复制方式。
  boot.initrd.systemd.services.copytoram = {
    before = [ "sysroot-nix-store.mount" ];
    path = with pkgs; [
      e2fsprogs
      findutils
      gnused
      kmod
    ];
    script = lib.mkForce ''
      set -euo pipefail

      toplevel=$(sed -n 's#.*init=\(/nix/store/[^ ]*\)/init.*#\1#p' /proc/cmdline)
      closure=/sysroot/iso/boot/closures/$(basename "$toplevel")
      narSize=$(cat "$closure/total-nar-size")

      # 新建 zram 设备（hot_add），zram0 留给系统的 zram 交换；
      # 设备容量只是上限，没写入的部分不占内存。
      modprobe zram
      dev=/dev/zram$(cat /sys/class/zram-control/hot_add)
      sysfs=/sys/block/$(basename "$dev")
      echo zstd > "$sysfs/comp_algorithm" || echo "copytoram: zstd unavailable, using the default compressor"
      echo $((narSize * 3 / 2 + 1024 * 1024 * 1024)) > "$sysfs/disksize"
      mkfs.ext4 -q -O ^has_journal -m 0 -L nix-store "$dev"

      mkdir -p /sysroot/nix/.ro-store /squashfs
      mount "$dev" /sysroot/nix/.ro-store
      mount -t squashfs -o loop,ro /sysroot/iso/nix-store.squashfs /squashfs
      echo "copytoram: copying $((narSize / 1024 / 1024)) MiB of $(basename "$toplevel") into RAM"
      sed 's#^/nix/store/#/squashfs/#' "$closure/store-paths" | xargs -d '\n' cp -a -t /sysroot/nix/.ro-store/
      cp "$closure/registration" /sysroot/nix/.ro-store/nix-path-registration
      mount -o remount,ro /sysroot/nix/.ro-store
      umount /squashfs

      # 释放启动介质；/iso 留一个空 tmpfs，免得系统启动后再去挂载已经拔掉的 U 盘。
      umount /sysroot/iso
      mount -t tmpfs -o size=1M,mode=0755 tmpfs /sysroot/iso
    '';
  };

  # 复制到内存时不再挂载 squashfs，/sysroot/nix/.ro-store 已由上面的服务挂好。
  boot.initrd.systemd.units.${roStoreMount} = {
    overrideStrategy = "asDropin";
    text = ''
      [Unit]
      ConditionKernelCommandLine=!copytoram
    '';
  };
}
