"""在 QEMU 里启动 ISO 的各个启动项，经串口操作 GRUB 菜单并检查系统状态。

用法：boot-test <iso> [用例名 ...]（不给用例名则全部运行）

GRUB 菜单同时输出到串口：测试按菜单路径选中启动项，按 e 在内核参数末尾追加
console=ttyS0，再 Ctrl+X 启动；系统起来后串口上的 getty 自动登录 live（fish），
在里面执行检查命令。
"""

import os
import re
import select
import subprocess
import sys
import time

OVMF = os.environ["OVMF"]
DOWN = b"\x1b[B"
# 每个用例的完整串口输出
LOG_DIR = os.environ.get("BOOT_TEST_LOGS", "boot-test-logs")

# 菜单位置（见 iso/default.nix）：顶层 0 Console、1 Console (copy to RAM)、2 XFCE、
# 3 XFCE (copy to RAM)、4 AMD >、5 NVIDIA >、6 Intel >、7 LTS >；子菜单内顺序相同。
CASES = [
    # 名称, 固件, 介质, 菜单路径, 允许 degraded（GPU 启动项在没有该 GPU 的虚拟机里可能有服务失败）
    ("bios-cdrom-console", "bios", "cdrom", [0], False),
    ("bios-usb-console", "bios", "usb", [0], False),
    ("uefi-cdrom-console", "uefi", "cdrom", [0], False),
    ("uefi-usb-console", "uefi", "usb", [0], False),
    ("uefi-xfce", "uefi", "cdrom", [2], False),
    ("uefi-lts-console-copytoram", "uefi", "cdrom", [7, 1], False),
    ("uefi-amd-console", "uefi", "cdrom", [4, 0], True),
    ("uefi-nvidia-xfce", "uefi", "cdrom", [5, 2], True),
    ("uefi-intel-console", "uefi", "cdrom", [6, 0], True),
    ("uefi-lts-nvidia-console", "uefi", "cdrom", [7, 5, 0], True),
]


class Failure(Exception):
    pass


class VM:
    def __init__(self, iso, firmware, media, memory_mib, log_path):
        args = [
            "qemu-system-x86_64", "-enable-kvm", "-cpu", "host", "-smp", "2",
            "-m", str(memory_mib), "-display", "none", "-vga", "std",
            "-serial", "stdio", "-monitor", "none",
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
        self.log_file = open(log_path, "wb")

    def send(self, data):
        self.proc.stdin.write(data)
        self.proc.stdin.flush()

    def expect(self, pattern, timeout):
        """读取串口直到匹配 pattern（bytes 正则），返回匹配对象；匹配前的内容被丢弃。"""
        regex = re.compile(pattern)
        deadline = time.monotonic() + timeout
        while True:
            m = regex.search(self.buf)
            if m:
                self.buf = self.buf[m.end():]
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
        """在 fish 里执行命令，返回打印在 <tag>:…:<tag> 之间的输出。"""
        # 命令替换放在双引号里，输出为空时也是一个参数；回显的命令行里没有 "<tag>:"，不会误匹配。
        self.send(f"printf '%s:%s:%s\\n' {tag} \"$({command} 2>&1 | string join ' ')\" {tag}\r".encode())
        m = self.expect(tag.encode() + rb":(.*?):" + tag.encode(), timeout)
        return m.group(1).decode(errors="replace").strip()

    def close(self):
        self.proc.kill()
        self.proc.wait()
        self.log_file.close()


def run_case(iso, name, firmware, media, path, allow_degraded):
    copytoram = name.endswith("copytoram")
    # 复制到内存只复制该启动项的闭包（压缩存放在 zram 里），不随 ISO 大小增长。
    memory = 8192 if copytoram else 4096

    os.makedirs(LOG_DIR, exist_ok=True)
    vm = VM(iso, firmware, media, memory, os.path.join(LOG_DIR, f"{name}.log"))
    try:
        # GRUB 菜单出现后，按路径逐层选中；先按一次方向键停住倒计时。
        vm.expect(rb"Console \(copy to RAM\)", 120)
        time.sleep(1)
        for depth, index in enumerate(path):
            vm.send(DOWN)
            time.sleep(0.3)
            vm.send(b"\x1b[A")
            time.sleep(0.3)
            for _ in range(index):
                vm.send(DOWN)
                time.sleep(0.3)
            if depth < len(path) - 1:
                vm.send(b"\r")
                time.sleep(1.5)
        # 编辑选中的启动项：光标起始于 setparams 行，下面是一个空行，再下面才是 linux 行；
        # 下移两行，Ctrl+E 到行尾追加参数，Ctrl+X 启动。
        vm.send(b"e")
        time.sleep(1.5)
        vm.send(DOWN + DOWN)
        time.sleep(0.5)
        vm.send(b"\x05 console=tty0 console=ttyS0,115200n8")
        time.sleep(0.5)
        vm.send(b"\x18")

        vm.expect(rb"login: live \(automatic login\)", 600)
        time.sleep(10)  # 等 bash 切换到 fish、starship 初始化
        vm.send(b"\r")

        state = vm.run("systemctl is-system-running --wait", "STATE", timeout=300)
        failed = vm.run("systemctl --failed --plain --no-legend", "FAILED")
        kernel = vm.run("uname -r", "KERNEL")
        print(f"     kernel {kernel}, state {state}, failed units: {failed or '-'}")
        if state != "running" and not (allow_degraded and state == "degraded"):
            raise Failure(f"system state is {state!r}")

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
        return True
    except Failure as e:
        print(f"     FAILED: {e}")
        tail = vm.log[-6000:].decode(errors="replace")
        print("     ---- serial log (tail) ----")
        print(tail)
        return False
    finally:
        vm.close()


def main():
    iso, *selected = sys.argv[1:]
    cases = [c for c in CASES if not selected or c[0] in selected]
    if not cases:
        sys.exit(f"no such test case; available: {', '.join(c[0] for c in CASES)}")
    failures = []
    for case in cases:
        print(f"==> {case[0]}", flush=True)
        start = time.monotonic()
        ok = run_case(iso, *case)
        print(f"    {'ok' if ok else 'FAIL'} ({time.monotonic() - start:.0f}s)", flush=True)
        if not ok:
            failures.append(case[0])
    if failures:
        sys.exit(f"failed: {', '.join(failures)}")


main()
