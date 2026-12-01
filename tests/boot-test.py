"""在 QEMU 里启动 ISO 的各个启动项，经串口操作 GRUB 菜单并检查系统状态。

用法：boot-test <iso> [用例名 ...]（不给用例名则全部运行）

GRUB 菜单同时输出到串口：测试按菜单路径选中启动项，按 e 在内核参数末尾追加
console=ttyS0，再 Ctrl+X 启动；系统起来后串口上的 getty 自动登录 live（fish），
在里面执行检查命令。

输出（目录由 BOOT_TEST_LOGS 指定，默认 boot-test-logs/）：
  <用例>/serial.log            完整串口输出
  <用例>/{grub,boot,desktop}.png  显示器截图：GRUB 菜单、开机过程（bootvine）、开机完成后的 tty1 或 XFCE 桌面
  results.json、results.md     各用例结果（CI 汇总到运行摘要）
用例并行运行，并发数由 BOOT_TEST_JOBS 指定（默认 2）。
"""

import json
import os
import re
import select
import socket
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

OVMF = os.environ["OVMF"]
# GRUB 的菜单与编辑器都支持 Emacs 风格的 Ctrl-N / Ctrl-P（下 / 上）。不用方向键：方向键是
# 3 字节的转义序列（ESC [ B），虚拟机负载高时 GRUB 可能把 ESC 单独读成"返回"、丢掉后面两个字节，
# 光标就会停在错误的位置（CI 上两个用例因此进错了启动项）。
NEXT = b"\x0e"
PREV = b"\x10"
# 终端控制序列（CSI 与 OSC）
ANSI = re.compile(rb"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07]*\x07")
LOG_DIR = os.environ.get("BOOT_TEST_LOGS", "boot-test-logs")
JOBS = int(os.environ.get("BOOT_TEST_JOBS", "2"))

# 菜单位置（见 iso/default.nix）：顶层 0 Console、1 Console (copy to RAM)、2 XFCE、
# 3 XFCE (copy to RAM)、4 Minimal、5 AMD >、6 NVIDIA >、7 Intel >、8 LTS >、9 Network install >；
# GPU 与 LTS 子菜单内同样从 Console、Console (copy to RAM)、XFCE … 开始（没有 Minimal）。
CASES = [
    # 名称, 固件, 介质, 菜单路径, 允许 degraded（GPU 启动项在没有该 GPU 的虚拟机里可能有服务失败）
    ("bios-cdrom-console", "bios", "cdrom", [0], False),
    ("bios-usb-console", "bios", "usb", [0], False),
    ("uefi-cdrom-console", "uefi", "cdrom", [0], False),
    ("uefi-usb-console", "uefi", "usb", [0], False),
    ("uefi-xfce", "uefi", "cdrom", [2], False),
    ("uefi-lts-console-copytoram", "uefi", "cdrom", [8, 1], False),
    ("uefi-amd-console", "uefi", "cdrom", [5, 0], True),
    ("uefi-nvidia-xfce", "uefi", "cdrom", [6, 2], True),
    ("uefi-intel-console", "uefi", "cdrom", [7, 0], True),
    ("uefi-lts-nvidia-console", "uefi", "cdrom", [8, 5, 0], True),
    # 最小镜像在宣称的最低内存下运行
    ("bios-cdrom-minimal", "bios", "cdrom", [4], False),
    ("uefi-usb-minimal", "uefi", "usb", [4], False),
    # lilithya-netboot：启动后它的 TUI 应出现在串口上并开始配置网络
    ("bios-cdrom-netboot", "bios", "cdrom", [9, 0], False),
    ("uefi-usb-netboot", "uefi", "usb", [9, 0], False),
]
# 最小镜像在 GRUB 菜单里写明的最低内存（MiB），测试就用这么多内存启动。
MINIMAL_MEMORY = 256

print_lock = threading.Lock()


class Failure(Exception):
    pass


class VM:
    def __init__(self, iso, firmware, media, memory_mib, case_dir):
        self.case_dir = case_dir
        self.monitor_path = os.path.join(case_dir, "monitor.sock")
        args = [
            "qemu-system-x86_64", "-enable-kvm", "-cpu", "host", "-smp", "2",
            "-m", str(memory_mib), "-display", "none", "-vga", "std",
            "-serial", "stdio", "-monitor", f"unix:{self.monitor_path},server,nowait",
            "-nic", "user,model=virtio-net-pci",
        ]
        if firmware == "uefi":
            args += ["-bios", OVMF]
        if media == "cdrom":
            args += ["-cdrom", iso]
        else:
            args += [
                "-drive", f"file={iso},format=raw,if=none,id=usb,readonly=on",
                "-device", "qemu-xhci", "-device", "usb-storage,drive=usb",
            ]
        self.proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.buf = b""
        self.log = b""
        self.log_file = open(os.path.join(case_dir, "serial.log"), "wb")
        self.screenshots = []

    def send(self, data):
        self.proc.stdin.write(data)
        self.proc.stdin.flush()

    def expect(self, pattern, timeout, screen=False):
        """读取串口直到匹配 pattern（bytes 正则），返回匹配对象；匹配前的内容被丢弃。

        screen=True 时去掉终端控制序列再匹配：全屏界面逐格定位光标输出，
        屏幕上连续的文字在串口数据里会被转义序列隔开。"""
        regex = re.compile(pattern)
        deadline = time.monotonic() + timeout
        while True:
            text = ANSI.sub(b"", self.buf) if screen else self.buf
            m = regex.search(text)
            if m:
                # screen 模式下位置对不上原始数据，整段丢弃
                self.buf = b"" if screen else self.buf[m.end():]
                return m
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise Failure(f"timed out after {timeout}s waiting for {pattern!r}")
            ready, _, _ = select.select([self.proc.stdout], [], [], min(remaining, 1))
            if ready:
                chunk = os.read(self.proc.stdout.fileno(), 65536)
                if not chunk:
                    raise Failure("QEMU exited")
                self.buf += chunk
                self.log += chunk
                self.log_file.write(chunk)
                self.log_file.flush()

    def run(self, command, tag, timeout=120):
        """在登录 shell（完整版是 fish，最小镜像是 bash）里执行命令，返回打印在 <tag>:…:<tag> 之间的输出。"""
        # 写法对 fish 与 bash 都有效。命令替换放在双引号里，输出为空时也是一个参数；
        # 回显的命令行里没有 "<tag>:"，不会误匹配。
        self.send(f"printf '%s:%s:%s\\n' {tag} \"$({command} 2>&1 | tr '\\n' ' ')\" {tag}\r".encode())
        m = self.expect(tag.encode() + rb":(.*?):" + tag.encode(), timeout)
        return m.group(1).decode(errors="replace").strip()

    def screenshot(self, name):
        """经 QEMU 监视器截取显示器画面；截图失败不影响测试结果。"""
        path = os.path.join(self.case_dir, f"{name}.png")
        try:
            with socket.socket(socket.AF_UNIX) as s:
                s.connect(self.monitor_path)
                s.sendall(f"screendump {path} -f png\n".encode())
                time.sleep(1)
            if os.path.exists(path):
                self.screenshots.append(os.path.basename(path))
        except OSError:
            pass

    def close(self):
        self.proc.kill()
        self.proc.wait()
        self.log_file.close()
        if os.path.exists(self.monitor_path):
            os.remove(self.monitor_path)


def check_title(name, title):
    """确认按菜单路径打开的正是用例名对应的启动项（菜单顺序变了而测试没跟着改时会在这里失败）。"""
    parts = set(name.split("-"))
    expected = {
        "LTS": "lts" in parts,
        "AMD": "amd" in parts,
        "NVIDIA": "nvidia" in parts,
        "Intel": "intel" in parts,
        "Console": "console" in parts,
        "XFCE": "xfce" in parts,
        "Minimal": "minimal" in parts,
        "copy to RAM": "copytoram" in parts,
    }
    wrong = [word for word, want in expected.items() if (word in title) != want]
    if wrong:
        raise Failure(f"menu path opened {title!r}, which does not match the case ({', '.join(wrong)})")
    if ("netboot" in parts) != title.startswith("lilithya-netboot"):
        raise Failure(f"menu path opened {title!r}, which does not match the case (lilithya-netboot)")


def check_netboot(vm):
    """lilithya-netboot 不是 NixOS（没有 systemd 与自动登录）：它的 TUI 出现并开始配置网卡即可。"""
    # GRUB 菜单里也有 "lilithya-netboot" 字样，所以以 TUI 自己的标题与网络初始化的提示为准。
    vm.expect(rb"Network Installer", 120, screen=True)
    vm.expect(rb"Bringing up network interfaces|Configuring eth\d|Waiting for link", 120, screen=True)
    time.sleep(5)
    vm.screenshot("desktop")


def check_nixos(vm, name, result, allow_degraded, copytoram):
    # 开机过程中 bootvine 在显示器上画依赖树；它接管控制台后 systemd 不再往串口打印状态，
    # 所以以最早出现的 "Reached target" 为准，稍等片刻再截图。
    vm.expect(rb"Reached target", 600)
    time.sleep(2)
    vm.screenshot("boot")

    vm.expect(rb"login: live \(automatic login\)", 600)
    time.sleep(10)  # 等完整版的 bash 切换到 fish、starship 初始化
    vm.send(b"\r")

    state = vm.run("systemctl is-system-running --wait", "STATE", timeout=300)
    result["state"] = state
    result["failed_units"] = vm.run("systemctl --failed --plain --no-legend", "FAILED")
    result["kernel"] = vm.run("uname -r", "KERNEL")
    # 开机完成后实际占用的内存（MemTotal − MemAvailable）
    result["ram_used_mib"] = int(vm.run(
        "awk '/^MemTotal:/ { t = $2 } /^MemAvailable:/ { a = $2 } END { print int((t - a) / 1024) }' /proc/meminfo",
        "RAM",
    ))
    # tty1 上的横幅与提示符，或 XFCE 桌面
    time.sleep(5)
    vm.screenshot("desktop")
    if state != "running" and not (allow_degraded and state == "degraded"):
        raise Failure(f"system state is {state!r}")

    if "minimal" not in name:
        # bootvine 在开机时运行（sysinit.target 拉起），开机完成后退出；检查它启动过且正常结束。
        bootvine = vm.run("systemctl show -P Result,ExecMainStartTimestampMonotonic bootvine.service", "BOOTVINE")
        # systemctl show 按自身顺序逐行输出属性值，这里不依赖顺序。
        values = bootvine.split()
        if "success" not in values or not any(v.isdigit() and v != "0" for v in values):
            raise Failure(f"bootvine did not run: {bootvine!r}")

    if "xfce" in name:
        dm = vm.run("systemctl is-active display-manager", "DM")
        if dm != "active":
            raise Failure(f"display-manager is {dm!r}")
    if copytoram:
        # /nix/.ro-store 应是 zram 上的 ext4（而不是 ISO 里的 squashfs），启动介质已释放。
        store = vm.run("findmnt -no SOURCE,FSTYPE /nix/.ro-store", "STORE")
        if not re.fullmatch(r"/dev/zram\d+\s+ext4", store):
            raise Failure(f"/nix/.ro-store is {store!r}, expected ext4 on zram")
        iso_fs = vm.run("findmnt -no FSTYPE /iso", "ISOFS")
        if iso_fs != "tmpfs":
            raise Failure(f"/iso is {iso_fs!r}, expected the empty tmpfs")


def run_case(iso, name, firmware, media, path, allow_degraded):
    copytoram = name.endswith("copytoram")
    # 复制到内存只复制该启动项的闭包（压缩存放在 zram 里），不随 ISO 大小增长。
    if copytoram:
        memory = 8192
    elif "minimal" in name:
        memory = MINIMAL_MEMORY
    else:
        memory = 4096
    case_dir = os.path.join(LOG_DIR, name)
    os.makedirs(case_dir, exist_ok=True)

    result = {"name": name, "ok": False, "memory_mib": memory, "ram_used_mib": None,
              "kernel": "", "state": "", "failed_units": "", "error": ""}
    start = time.monotonic()
    vm = VM(iso, firmware, media, memory, case_dir)
    try:
        # GRUB 菜单出现后先按一次下、上：停住倒计时，光标仍在第一项（默认项），再截图。
        vm.expect(rb"Console \(copy to RAM\)", 120)
        time.sleep(1)
        vm.send(NEXT)
        time.sleep(0.3)
        vm.send(PREV)
        time.sleep(0.5)
        vm.screenshot("grub")
        # 按路径逐层选中；进入子菜单后光标总在第一项。
        for depth, index in enumerate(path):
            for _ in range(index):
                vm.send(NEXT)
                time.sleep(0.3)
            if depth < len(path) - 1:
                vm.send(b"\r")
                time.sleep(1.5)
        # 编辑选中的启动项：光标起始于 setparams 行，下面是一个空行，再下面才是 linux 行；
        # 下移两行，Ctrl+E 到行尾追加参数，Ctrl+X 启动。
        vm.send(b"e")
        title = vm.expect(rb"setparams '([^']*)'", 30).group(1).decode(errors="replace")
        check_title(name, title)
        time.sleep(1.5)
        vm.send(NEXT + NEXT)
        time.sleep(0.5)
        vm.send(b"\x05 console=tty0 console=ttyS0,115200n8")
        time.sleep(0.5)
        vm.send(b"\x18")

        if "netboot" in name:
            check_netboot(vm)
        else:
            check_nixos(vm, name, result, allow_degraded, copytoram)
        result["ok"] = True
    except Failure as e:
        result["error"] = str(e)
        vm.screenshot("failure")
    finally:
        vm.close()
        result["seconds"] = round(time.monotonic() - start)
        result["screenshots"] = vm.screenshots

    with print_lock:
        print(f"==> {name}: {'ok' if result['ok'] else 'FAIL'} ({result['seconds']}s)")
        print(f"     kernel {result['kernel'] or '-'}, state {result['state'] or '-'}, "
              f"RAM used {result['ram_used_mib'] if result['ram_used_mib'] is not None else '-'}"
              f"/{memory} MiB, failed units: {result['failed_units'] or '-'}")
        if not result["ok"]:
            print(f"     FAILED: {result['error']}")
            print("     ---- serial log (tail) ----")
            print(vm.log[-6000:].decode(errors="replace"))
        sys.stdout.flush()
    return result


def write_results(results):
    with open(os.path.join(LOG_DIR, "results.json"), "w") as f:
        json.dump(results, f, indent=2)
    lines = [
        "| Case | Result | Time | Kernel | State | RAM used / VM | Failed units | Screenshots |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ]
    for r in results:
        cells = [
            f"`{r['name']}`",
            "✅ pass" if r["ok"] else f"❌ {r['error']}",
            f"{r['seconds']}s",
            r["kernel"] or "-",
            r["state"] or "-",
            f"{r['ram_used_mib'] if r['ram_used_mib'] is not None else '-'} / {r['memory_mib']} MiB",
            r["failed_units"].replace("|", "\\|") or "-",
            ", ".join(r["screenshots"]) or "-",
        ]
        lines.append("| " + " | ".join(cells) + " |")
    with open(os.path.join(LOG_DIR, "results.md"), "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    iso, *selected = sys.argv[1:]
    cases = [c for c in CASES if not selected or c[0] in selected]
    if not cases:
        sys.exit(f"no such test case; available: {', '.join(c[0] for c in CASES)}")
    os.makedirs(LOG_DIR, exist_ok=True)
    with ThreadPoolExecutor(max_workers=JOBS) as pool:
        results = list(pool.map(lambda case: run_case(iso, *case), cases))
    write_results(results)
    failures = [r["name"] for r in results if not r["ok"]]
    if failures:
        sys.exit(f"failed: {', '.join(failures)}")


main()
