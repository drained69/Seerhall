#!/usr/bin/env python3
"""Runs scripts/deploy.sh in a pseudo-terminal, like a person at a shell,
and types the key password when gnokey asks for it. Used by e2e.sh to check
the interactive path (no PASSWORD variable).

    tty-deploy.py <password> <deploy.sh>   (NS, KEY, ... in the environment)
"""
import os
import pty
import sys

password, script = sys.argv[1].encode(), sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", script])

out = b""
typed = 0
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
    sys.stdout.buffer.write(chunk)
    sys.stdout.flush()
    # gnokey prompts once per package; answer each prompt exactly once
    if out.count(b"Enter password") > typed:
        typed += 1
        os.write(fd, password + b"\n")
_, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status))
