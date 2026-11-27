"""Launches "build/Lax Pen.app" with a replay script and screenshots every mark.

Usage: python3 scripts/testing/run_app.py <replay file> <screenshot dir> [extra seconds]
The app binary is run directly from the shell so it inherits this terminal's permissions.
"""
import os
import queue
import subprocess
import sys
import threading
import time

replay, shots = sys.argv[1], sys.argv[2]
extra = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
os.makedirs(shots, exist_ok=True)
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
binary = os.path.join(root, "build/Lax Pen.app/Contents/MacOS/LaxPen")
env = dict(os.environ, NIB_REPLAY=os.path.abspath(replay))
app = subprocess.Popen([binary], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, text=True, bufsize=1)
lines = queue.Queue()
threading.Thread(target=lambda: [lines.put(l) for l in app.stdout], daemon=True).start()
try:
    while True:
        try:
            line = lines.get(timeout=60)
        except queue.Empty:
            print("no mark for 60 s, stopping (missing 'end' mark?)", flush=True)
            break
        line = line.rstrip()
        if "Lax Pen: " in line:
            print("log", line[line.index("Lax Pen: "):], flush=True)
        if not line.startswith("NIB-MARK "):
            continue
        name = line[len("NIB-MARK "):]
        print("mark", name, f"{time.time():.3f}", flush=True)
        if name == "end":
            break
        if name.startswith("replay-error"):
            break
        subprocess.run(["screencapture", "-x", os.path.join(shots, name + ".png")], check=True)
    time.sleep(extra)
finally:
    app.terminate()
    try:
        app.wait(timeout=5)
        print("app exited with", app.returncode)
    except subprocess.TimeoutExpired:
        app.kill()
        print("app did not quit in time, killed")
