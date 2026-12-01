#!/usr/bin/env bash
# cache.nixos.org 上没有、每次都要在 CI 里编译的耗时软件包（xmtr、bootvine 等 Rust 程序，
# catppuccin 求值期要用的 whiskers，NVIDIA 驱动、自打包软件等），连同闭包保存为一个签名的
# 本地二进制缓存，由 actions/cache 在运行之间保留，下次构建时作为额外的 substituter 使用。
# 各启动项的配置、initrd 等构建很快、闭包又很大，不缓存。
#
#   nix-cache.sh options   打印 nix build 用的 --option 参数（缓存不存在时什么也不打印）
#   nix-cache.sh save      把本次运行里的这些路径写成新的缓存目录
#   nix-cache.sh stats     打印缓存规模
set -euo pipefail

dir=${NIX_LOCAL_CACHE:?NIX_LOCAL_CACHE is not set}
keyName=akaere-live-ci-1
# 要缓存的软件包（store 路径名中的软件名）
packages='xmtr|bootvine|whiskers|catppuccin-palette|gpu-burn|nvidia-x11|nvidia-mft|nvidia-mft-kernel|partclone|clonezilla|mbw|intel-mlc|lilithya-kernel-x86_64|lilithya-initrd-x86_64'

case ${1:-} in
  options)
    if [ -f "$dir/key.pub" ]; then
      echo "--option extra-substituters file://$dir --option extra-trusted-public-keys $(cat "$dir/key.pub")"
    fi
    ;;

  save)
    new=$dir.new
    rm -rf "$new"
    mkdir -p "$new"
    if [ -f "$dir/key.sec" ]; then
      cp "$dir/key.sec" "$dir/key.pub" "$new/"
    else
      nix key generate-secret --key-name "$keyName" > "$new/key.sec"
      nix key convert-secret-to-public < "$new/key.sec" > "$new/key.pub"
    fi

    # 本次运行里存在的、上面这些软件包的输出路径（没有 cache.nixos.org 签名的才需要缓存）
    nix path-info --all --json 2>/dev/null |
      jq -r --arg packages "$packages" '
        (if type == "array" then .[] else to_entries[] | .value + {path: .key} end)
        | select(.path | endswith(".drv") | not)
        | select(.ca == null)
        | select((.signatures // []) | any(startswith("cache.nixos.org-")) | not)
        | select(.path | test("^/nix/store/[a-z0-9]{32}-(\($packages))(-[0-9]|$)"))
        | .path' > "$new/paths"

    xargs -r -a "$new/paths" nix copy \
      --to "file://$new?compression=zstd&parallel-compression=true&secret-key=$new/key.sec"
    rm -rf "$dir"
    mv "$new" "$dir"
    "$0" stats
    ;;

  stats)
    if [ -f "$dir/paths" ]; then
      echo "$(wc -l < "$dir/paths") packages, $(find "$dir/nar" -type f 2>/dev/null | wc -l) store paths, $(du -sh "$dir" | cut -f1) compressed"
    else
      echo "empty"
    fi
    ;;

  *)
    echo "usage: $0 options|save|stats" >&2
    exit 2
    ;;
esac
