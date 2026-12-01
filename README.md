# Akaere's NixOS Live CD

基于 NixOS 26.05（最新稳定版）的 Live CD：**一个 ISO**，通过 GRUB 启动菜单选择桌面、GPU 驱动栈、内核和是否复制到内存。由 GitHub Actions 自动构建。

## 下载

打开仓库的 [Actions](../../actions/workflows/build.yml) 页面，选择一次成功的运行，在 Artifacts 中下载 `akaere-nixos-live-…`（内含 ISO、`SHA256SUMS` 与 `report/`，保留 14 天）。运行摘要页有构建报告：ISO 校验和、各步骤耗时、启动测试结果、各启动项大小、关键组件与全部软件包的版本。ISO 根目录的 `versions.md`、`packages.md` 也是这份版本清单。

写入 U 盘：

```sh
sudo dd if=akaere-nixos-live-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

ISO 同时支持 BIOS 与 UEFI（光盘与 U 盘），**不支持 Secure Boot**，启动前请在固件里关闭。

## 启动菜单

```
Console                                  ← 默认，10 秒后自动启动
Console (copy to RAM)
XFCE Desktop
XFCE Desktop (copy to RAM)
Minimal · low memory (256 MB RAM or more)   最小镜像，见下文
GPU: AMD (ROCm)  >         Console / XFCE，各含 copy to RAM
GPU: NVIDIA (CUDA)  >
GPU: Intel (oneAPI)  >
Linux 6.x LTS kernel  >    与上面相同的整套启动项，换成 LTS 内核
Network install  >         lilithya-netboot：在线安装其它发行版（见下文）
Troubleshooting  >         nomodeset、串口控制台（ttyS0, 115200）、详细启动日志
Memtest86+ (RAM test)
UEFI Shell                 （仅 UEFI）
UEFI Firmware Settings     （仅 UEFI）
Reboot
Shut down
```

菜单按键：`↑↓` 选择，`Enter` 启动，`Esc` 返回上级，`e` 编辑内核参数，`c` 进入 GRUB 命令行，`t` 切换为纯文本菜单（显卡不支持图形模式时）。有串口时菜单同时输出到 `ttyS0`。

| 维度 | 选项 | 说明 |
| --- | --- | --- |
| 内核 | 最新稳定内核（默认） / LTS | `linuxPackages_latest` / `linuxPackages`；ZFS 只在 LTS 启动项中提供 |
| 桌面 | Console / XFCE | XFCE 由 LightDM 自动登录，附带 Firefox、GParted |
| GPU | 通用 / AMD / NVIDIA / Intel | 见下文 |
| 复制到内存 | 否 / 是 | `copytoram`：开机时只把所选启动项用到的系统文件读进内存（zstd 压缩的 zram 盘，约占解压后大小的一半，例如 Console 启动项约 2.5 GB），之后即可拔掉 U 盘 |

GPU 启动项：

- **通用**：内核自带驱动（amdgpu、i915/xe、nouveau）与 Mesa，适合任何机器。
- **AMD**：ROCm（HIP 运行时、OpenCL）、`rocminfo`、`rocm-smi`、`amdgpu_top`。
- **NVIDIA**：官方驱动（开源内核模块，需 Turing / RTX 20 及更新的 GPU；更老的卡用通用启动项）、CUDA 工具包、`nvidia-smi`、`gpu-burn`。NVIDIA 驱动无法使用时，XFCE 自动退回 modesetting / fbdev 显示。
- **Intel**：Level Zero / OpenCL 计算运行时、VA-API 媒体驱动、`intel_gpu_top`。

三家 GPU 启动项都带有 `nvtop`、`clinfo`、`clpeak`、`vulkaninfo`、`glxinfo`、`memtest_vulkan`、`vainfo`、`vdpauinfo`、`xmrig`。

### 网络安装（lilithya-netboot）

`Network install` 子菜单启动 [lilithya-netboot](https://git.pysio.online/pysio/net-boot)：一个约 7 MB 的网络安装启动器（内核与 initrd 随 ISO 附带，BIOS 与 UEFI 均可）。在它的界面里配置网络（DHCP / 静态 IPv4 / IPv6 / VLAN / 代理）、选择地区与发行版（Debian、Ubuntu、Fedora、Rocky、AlmaLinux、CentOS Stream、openSUSE、Arch、Alpine），安装程序从该地区的镜像下载并用 kexec 启动。子菜单里另有串口控制台（ttyS0、ttyS1 / IPMI SOL）与纯 ASCII 显示的启动项。它的版本由 `flake.lock` 中的 `net-boot` 输入决定，`nix flake update net-boot` 即可更新。

### 最小镜像

给 512 MB 及以下内存的老机器、小 VPS 用的救援启动项（LTS 内核），在虚拟机里实测 **256 MB 内存可以启动（BIOS 与 UEFI），开机后占用约 110 MB**；完整版 Console 在 512 MB 下开机后占用约 220 MB。只用 BIOS 启动时 192 MB 也能启动，再低就会在 initrd 解压阶段耗尽内存。

| | 完整版 Console | 最小镜像 |
| --- | --- | --- |
| initrd（压缩 / 解压后） | 33 MB zstd / 89 MB | 22 MB xz -9e / 65 MB |
| 闭包大小 | 4.2 GB | 2.2 GB（其中 0.9 GB 是只放在 ISO 上的固件） |
| 网络 | NetworkManager | systemd-networkd（有线自动 DHCP）+ iwd（无线：`iwctl station wlan0 connect <SSID>`） |
| 终端 | fish + starship、kmscon（Nerd Font） | bash、内核控制台 |
| 常驻服务 | 含 Home Manager、bootvine、fwupd、虚拟机客户机服务等 | 只保留必需的；sshd 有连接时才启动 |

另外：日志最多占 16 MB 内存；zram 交换为内存的 150%，并更积极地换出；不带 ZFS（守护进程与 ARC 太占内存）、文档和字体；不提供复制到内存。软件包是 base.nix 的救援工具（parted、gdisk、testdisk、ddrescue、cryptsetup、smartmontools、nvme-cli、tcpdump、vim 等）加 htop、tmux、ethtool、wget、pv、lm_sensors。

## 默认设置

- 用户 `live`，密码 `live`，免密 `sudo`；`root` 无密码。
- 所有 tty 与串口控制台自动登录 `live`。
- SSH 已开启：`ssh live@<IP>`（密码 `live`）。root 需先 `sudo passwd root` 才能通过 SSH 登录。
- 网络由 NetworkManager 管理，无线网络用 `nmtui` 连接。
- 开机时由 [bootvine](https://codeberg.org/wvhulle/bootvine) 在控制台上实时显示 systemd 任务的依赖树（initrd 与系统启动阶段）。
- 登录后显示横幅：启动项、系统与启动方式、主机厂商/型号/序列号、主板、固件（UEFI/BIOS 与版本）、CPU（插槽 × 型号、核心/线程）、内存（总量与内存条插槽）、显卡、磁盘、网卡（状态、速率、MAC、IP）、BMC 地址（有 IPMI 时）。
- Shell：fish + starship（Catppuccin Macchiato）+ fzf.fish + grc，tmux 前缀键为 `Ctrl+A`。登录 shell 仍是 bash，交互时自动切换到 fish。
- 时区 Asia/Shanghai，语言 en_US.UTF-8，区域格式 zh_CN.UTF-8。
- 日志只存内存；挂起键、休眠键和合盖不做任何动作；zram 交换（zstd）。
- 内置 Nix（已开启 flakes）与 `nixos-install`，可以直接在 Live 环境里安装 NixOS。
- 已开启 QEMU、VMware 客户机服务；Hyper-V 驱动按需自动加载。

tty 由 kmscon 接管，使用 Maple Mono NF CN 字体（TrueType、真彩色），可以显示 starship 的 Nerd Font 图标和中文；XFCE 终端使用同一字体。串口控制台仍是普通的 agetty。

## 软件

| 类别 | 软件 |
| --- | --- |
| 硬件信息 / 固件 | dmidecode、lspci、lsusb、hwdata、lm_sensors、fwupd、mstflint、NVIDIA MFT（`mst`、`mlxconfig`、`flint`、`mlxlink`、`mlxfwreset` 等，含 `mst_pci` 内核模块）、ipmitool、全部固件与 CPU 微码 |
| 磁盘 | smartmontools、nvme-cli、hdparm、storcli、Clonezilla（`clonezilla`、`ocs-sr`）、partclone、cryptsetup、xfsprogs、btrfs-progs、ntfs-3g、exfatprogs、parted、gdisk、testdisk、ddrescue、pv |
| 压力测试 / 跑分 | s-tui、stress、sysbench、memtester、mbw、Intel MLC（`mlc`）、stressapptest、y-cruncher、fio |
| 监控 | btop、htop、fastfetch |
| 终端 | fish、starship、tmux、zellij、carapace |
| 编辑器 | neovim、vim、nano |
| 网络 | curl、wget、nmap、ethtool、iperf3、nexttrace、xmtr、traceroute、dig、dufs、tcpdump、socat |
| 其它 | git、jq、tree、gnupg、ffmpeg、zip、unzip、7zz、zstd |

## 本地构建

需要开启 flakes 的 Nix（x86_64-linux）。所有启动项的闭包解压后有几十 GB，请预留足够的磁盘空间。

```sh
nix build .#iso
ls result/iso/
```

单独构建某个启动项的系统（名称为 `<kernel>-<gpu>-<desktop>`，如 `latest-nvidia-xfce`、`lts-generic-console`）：

```sh
nix build .#nixosConfigurations.latest-generic-console.config.system.build.toplevel
```

更新软件包与内核：`nix flake update`，提交 `flake.lock` 后 CI 会重新构建。

## 测试

`tests/boot-test.py` 在 QEMU（KVM）里启动 ISO：经串口操作 GRUB 菜单选中启动项，追加 `console=ttyS0` 后启动，等串口自动登录 `live`，再检查 `systemctl is-system-running` 为 `running`、bootvine 在开机时运行并正常结束（GPU 启动项在没有对应显卡的虚拟机里允许 `degraded`），XFCE 启动项检查 `display-manager` 已运行，复制到内存的启动项检查 Nix store 位于 zram 上、启动介质已释放，最小镜像用 256 MB 内存启动，lilithya-netboot 检查它的界面出现并开始配置网卡；每个用例都记录开机后占用的内存。用例覆盖 BIOS / UEFI、光盘 / U 盘、Console / XFCE、最小镜像、网络安装、三家 GPU、LTS 内核与复制到内存。

```sh
nix run .#boot-test -- result/iso/*.iso                      # 全部用例
nix run .#boot-test -- result/iso/*.iso uefi-xfce bios-usb-console   # 指定用例
```

每个用例会截取显示器画面：GRUB 菜单（`grub.png`）、开机过程（`boot.png`，bootvine 依赖树）与开机完成后的 tty1 或 XFCE 桌面（`desktop.png`），失败时另存 `failure.png`。截图、完整串口日志在 `boot-test-logs/<用例>/` 下，汇总在 `results.json`、`results.md`。用例默认 2 个并行（`BOOT_TEST_JOBS`）。

CI 在上传 ISO 之后运行这些测试（测试失败时 ISO 仍会保留在 Artifacts 中），测试日志与截图上传为 `boot-test-logs`。

## CI 构建速度

- cache.nixos.org 上没有、每次都要编译的软件包（xmtr、bootvine、NVIDIA 驱动、自打包软件等，列表见 `ci/nix-cache.sh`）连同闭包保存为签名的本地二进制缓存，由 GitHub Actions 缓存保留，下次构建直接下载；只在 `main` 上更新。
- squashfs 用 zstd 12 级：实测比 19 级只大约 4%，压缩快约 10 倍。
- 启动测试并行运行；磁盘空间足够时跳过清理 runner 预装软件。

## 结构

| 路径 | 作用 |
| --- | --- |
| `flake.nix` | 输入、启动项矩阵（内核 × GPU × 桌面共 16 个系统，另加最小镜像）、`packages.x86_64-linux.iso` |
| `modules/default.nix`、`modules/live.nix` | 所有启动项共用：账户、自动登录、SSH、日志、zram、横幅、内核、只登记当前启动项的 Nix 数据库 |
| `modules/full.nix` | 完整版：软件包、终端个性化、kmscon、bootvine、NetworkManager、XFCE、GPU、复制到内存等 |
| `modules/minimal.nix` | 最小镜像 |
| `modules/tty.nix` | kmscon 控制台与字体 |
| `modules/extra-packages.nix` | `pkgs/` 中自行打包的软件 |
| `modules/packages.nix` | 所有启动项共有的软件包 |
| `modules/kernel.nix` | 最新 / LTS 内核 |
| `modules/xfce.nix` | XFCE 桌面 |
| `modules/gpu/` | 通用 GPU 工具与 AMD / NVIDIA / Intel 驱动栈 |
| `modules/shell/` | fish、starship、tmux（Home Manager，`live` 与 `root` 共用） |
| `modules/banner.nix` | 登录横幅 |
| `modules/locale.nix` | 时区与语言 |
| `modules/copytoram.nix` | 复制到内存：只复制所选启动项的闭包 |
| `modules/xmtr.nix` | xmtr（免 sudo 的 raw socket 权限） |
| `pkgs/` | nixpkgs 中没有的软件包：mbw、Intel MLC、NVIDIA MFT（含内核模块）、Clonezilla（含 DRBL 与新版 partclone） |
| `iso/` | ISO 打包：zstd 压缩的 squashfs Nix store、GRUB（BIOS + UEFI）、启动菜单与主题 |
| `tests/boot-test.py` | QEMU 启动测试（`nix run .#boot-test`） |
| `.github/workflows/build.yml` | CI：推送到 `main` 或手动触发时构建 ISO、上传为 Artifact、运行启动测试，并在运行摘要里生成构建报告 |
| `ci/nix-cache.sh` | CI 的本地构建缓存 |
| `ci/report.sh` | 构建报告（运行摘要） |
| `iso/report.nix` | 关键组件与软件包版本清单 |

所有启动项共用同一个 squashfs，相同的 store 路径只存一份。
