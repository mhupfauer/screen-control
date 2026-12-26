#!/usr/bin/python3 -I
"""Edge cases of mac-screen that must be refused or handled. Sends no clicks or keys; moves the pointer once."""
import os, struct, subprocess, sys, tempfile

TOOL = os.path.expanduser("~/.local/bin/mac-screen")
LOCK = os.path.expanduser("~/.local/state/screen-control.lock")
ARMED = os.path.expanduser("~/.local/state/screen-control.armed")
bad = n = 0

def run(*args):
    return subprocess.run([TOOL, *args], capture_output=True, text=True, timeout=60)

def check(name, ok, detail=""):
    global bad, n
    n += 1
    if not ok:
        bad += 1
        print("WRONG", name, detail)

def expect(code, *args):
    p = run(*args)
    check(" ".join(map(repr, args)) or "(no arguments)", p.returncode == code, f"exit {p.returncode}, wanted {code}: {p.stderr[:150]}")

def size(path):
    with open(path, "rb") as f:
        return struct.unpack(">II", f.read(24)[16:24])

if run("describe").returncode != 5:
    sys.exit("a security dialog is open; close it first")

with tempfile.TemporaryDirectory() as t:
    run("shot", t + "/s.png"); W, H = size(t + "/s.png")

# invalid arguments
for a in ([], ["nonsense"], ["click"], ["click", "1"], ["click", "a", "b"], ["click", "nan", "1"], ["click", "inf", "1"],
          ["click", "-1", "5"], ["click", str(W), "5"], ["click", "5", str(H)], ["click", "1e9", "5"], ["drag", "1", "1", "2"],
          ["scroll", "5", "5"], ["scroll", "5", "5", "501"], ["scroll", "5", "5", "-99999"], ["type"], ["type", "a", "b"],
          ["type", "bell\a"], ["type", "esc\x1b[A"], ["key"], ["key", ""], ["key", "cmd+"], ["key", "hyper+a"], ["key", "nokey"],
          ["key", "a", "0"], ["key", "a", "101"], ["key", "a", "x"], ["shot"], ["shot", "/tmp/x.png", "1", "2"],
          ["zoom", "/tmp/x.png"], ["shot", "/no/such/folder/x.png"], ["shot", "/tmp/x.png", "0", "0", "0", "10"],
          ["shot", "/tmp/x.png", str(W - 20), "0", "100", "100"], ["shot", "/tmp/x.png", "-5", "0", "100", "100"]):
    expect(2, *a)

# --dialog without a dialog, with a stale approval, and where it makes no sense
expect(5, "click", "900", "500", "--dialog")
expect(5, "key", "esc", "--dialog")
with open(ARMED, "w") as f: f.write("1 900.0 500.0")
expect(5, "click", "900", "500", "--dialog")
expect(5, "arm", "900", "500")
check("arm without a dialog removes a stale approval", not os.path.exists(ARMED))
for a in (["type", "x"], ["move", "5", "5"], ["shot", "/tmp/x.png"], ["key", "a"], ["key", "cmd+q", "2"], ["key", "tab", "2"]):
    expect(2, *a, "--dialog")

# screenshots: size, odd names
with tempfile.TemporaryDirectory() as t:
    os.chdir(t)
    for name in ("a.png", "with space äö.png", "-dash.png", "noextension"):
        p = run("shot", name, "10", "10", "100", "50")
        check(f"shot {name!r}", p.returncode == 0 and size(os.path.join(t, name)) == (100, 50), p.stderr)
    p = run("shot", "full.png"); check("full shot", p.returncode == 0 and size("full.png") == (W, H), p.stderr)
    p = run("shot", "edge.png", str(W - 100), str(H - 50), "100", "50"); check("shot at the edge", p.returncode == 0 and size("edge.png") == (100, 50), p.stderr)
    p = run("zoom", "z.png", "10", "10", "100", "50"); check("zoom", p.returncode == 0 and size("z.png") in ((100, 50), (200, 100)), p.stderr)

p = run("check-layouts"); print("    ", p.stdout.strip()); check("keyboard layouts", p.returncode == 0)

# lock
def lock(text, age=0):
    with open(LOCK, "w") as f: f.write(text)
    t = os.stat(LOCK).st_mtime - age; os.utime(LOCK, (t, t))
other = subprocess.Popen(["sleep", "60"])
x, y = run("pos").stdout.split()
def move(): return run("move", x, y).returncode
lock(str(other.pid)); check("lock held by a live session", move() == 3)
check("release by a stranger", run("release").returncode == 3)
lock(str(other.pid), 130); check("lock idle for over 2 minutes", move() == 0)
for junk in ("garbage", "", "-1", "99999999999999999999"):
    lock(junk); check(f"lock file containing {junk!r}", move() == 0)
lock(str(other.pid)); other.kill(); other.wait(); check("lock of a dead session", move() == 0)
check("release", run("release").returncode == 0 and os.path.getsize(LOCK) == 0)

print(f"{n} checks, {bad} wrong")
sys.exit(bad > 0)
