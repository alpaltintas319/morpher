#!/usr/bin/python3
"""Top process of one vitals row, for VitalsCard: vitals-top.py cpu|ram|net|gpu

Prints e.g. "firefox · 34%". Processes of the same program are added up.
cpu and net compare two snapshots 0.7 s apart. net only sees TCP (no root)."""
import os, re, subprocess, sys, time

GAP = 0.7


def pids():
    me = os.getpid()
    return [int(p) for p in os.listdir("/proc") if p.isdigit() and int(p) != me]


def name(pid):
    # the program file is clearer than comm ("Isolated Web Co" -> firefox)
    try:
        return os.path.basename(os.readlink(f"/proc/{pid}/exe")).replace(" (deleted)", "")
    except OSError:
        try:
            return open(f"/proc/{pid}/comm").read().strip()
        except OSError:
            return ""


def add_up(per_pid):
    out = {}
    for pid, v in per_pid.items():
        n = name(pid)
        if n:
            out[n] = out.get(n, 0) + v
    return max(out.items(), key=lambda kv: kv[1], default=("", 0))


def cpu_ticks():
    out = {}
    for p in pids():
        try:
            f = open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()
            out[p] = int(f[11]) + int(f[12])
        except (OSError, IndexError):
            pass
    return out


def net_bytes():
    out = {}
    text = subprocess.run(["ss", "-tinpH"], capture_output=True, text=True).stdout
    owners = []
    for line in text.splitlines():
        if not line[:1].isspace():
            owners = [int(x) for x in re.findall(r"pid=(\d+)", line)][:1]
            key = " ".join(line.split()[3:5])
        elif owners:
            got = re.search(r"bytes_received:(\d+)", line)
            out[(owners[0], key)] = int(got.group(1)) if got else 0
    return out


def two(snapshot):
    a = snapshot()
    t = time.monotonic()
    time.sleep(GAP)
    b = snapshot()
    # only things seen twice: a new one's total is not a rate
    return {k: v - a[k] for k, v in b.items() if k in a and v > a[k]}, time.monotonic() - t


def main(key):
    if key == "cpu":
        diff, dt = two(cpu_ticks)
        n, v = add_up(diff)
        pct = 100 * v / os.sysconf("SC_CLK_TCK") / dt / os.cpu_count()
        return f"{n} · {pct:.0f}%" if n else "nothing"
    if key == "ram":
        mem = {}
        for p in pids():
            try:
                f = open(f"/proc/{p}/statm").read().split()
                mem[p] = int(f[1]) - int(f[2])     # without shared pages
            except (OSError, IndexError):
                pass
        n, v = add_up(mem)
        mb = v * os.sysconf("SC_PAGE_SIZE") / 2**20
        return f"{n} · {mb / 1024:.1f} GB" if mb >= 1024 else f"{n} · {mb:.0f} MB"
    if key == "net":
        diff, dt = two(net_bytes)
        per_pid = {}
        for (pid, _), v in diff.items():
            per_pid[pid] = per_pid.get(pid, 0) + v
        n, v = add_up(per_pid)
        if not n:
            return "no downloads right now"
        kb = v / dt / 1000
        return f"{n} · {kb / 1000:.1f} MB/s" if kb >= 1000 else f"{n} · {kb:.0f} KB/s"
    if key == "gpu":
        text = subprocess.run(["nvidia-smi", "pmon", "-c", "1", "-s", "u"], capture_output=True, text=True).stdout
        use = {}
        for line in text.splitlines():
            f = line.split()
            if line.startswith("#") or len(f) < 4 or not f[1].isdigit():
                continue
            use[int(f[1])] = int(f[3]) if f[3].isdigit() else 0
        n, v = add_up(use)
        return f"{n} · {v:.0f}%" if n else "nothing"
    sys.exit(2)


print(main(sys.argv[1] if len(sys.argv) > 1 else ""))
