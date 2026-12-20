"""Minimal pyvirtualdisplay reproducer: many short-lived X clients on one Display."""
import subprocess
import time

from pyvirtualdisplay import Display

with Display(visible=False, size=(800, 600)):
    for i in range(1, 101):
        try:
            subprocess.run(["xdpyinfo"], stdout=subprocess.DEVNULL, timeout=20, check=True)
        except subprocess.TimeoutExpired:
            print(f"client {i}: X server not responding -> deadlocked")
            raise SystemExit(1)
        print(f"client {i}: ok", flush=True)
        time.sleep(0.5)  # let Xvfb reset after the client disconnected
print("no hang after 100 clients")
