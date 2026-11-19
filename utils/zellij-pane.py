"""Keep a Zellij pane and its dev server's process group together."""
import os
import signal
import subprocess
import sys
import time


def send(pid, sig):
    try:
        os.killpg(pid, sig)
    except ProcessLookupError:
        return False
    return True


def main(command):
    stop = None

    def request_stop(signum, _frame):
        nonlocal stop
        stop = signum

    for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, request_stop)

    child = subprocess.Popen(command, start_new_session=True)
    try:
        while stop is None:
            status = child.poll()
            if status is not None:
                return status if status >= 0 else 128 - status
            time.sleep(0.05)
        return 128 + stop
    finally:
        send(child.pid, signal.SIGTERM)
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            child.poll()
            if not send(child.pid, 0):
                break
            time.sleep(0.05)
        send(child.pid, signal.SIGKILL)
        child.wait()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
