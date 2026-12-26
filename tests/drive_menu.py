#!/usr/bin/env python3
"""Drive an interactive program through a terminal, like a person would: wait for each
prompt, then type the answer.

    drive_menu.py LOG TIMEOUT COMMAND... -- PROMPT ANSWER [PROMPT ANSWER ...]

PROMPT is a regular expression that must appear in the output (after the previous answer);
ANSWER is typed followed by Enter. An ANSWER of ^C sends Ctrl-C instead. Exits with the
program's exit code, or 124 if a prompt did not appear within TIMEOUT seconds (the program
is then killed)."""
import os, pty, re, select, signal, sys, time

log, timeout = sys.argv[1], float(sys.argv[2])
rest = sys.argv[3:]
cut = rest.index('--')
cmd, steps = rest[:cut], rest[cut + 1:]
pairs = list(zip(steps[0::2], steps[1::2]))
ansi = re.compile(rb'\x1b\[[0-9;?]*[A-Za-z]')

pid, fd = pty.fork()
if pid == 0:
    # a test run started in the background has Ctrl-C ignored, and the program
    # would inherit that; a person at a terminal always has it working
    signal.signal(signal.SIGINT, signal.SIG_DFL)
    os.execvp(cmd[0], cmd)

out = open(log, 'wb')
seen = b''


def read_some(wait):
    global seen
    r, _, _ = select.select([fd], [], [], wait)
    if not r:
        return True
    try:
        data = os.read(fd, 65536)
    except OSError:
        return False
    if not data:
        return False
    out.write(data)
    out.flush()
    seen += ansi.sub(b'', data)
    return True


def give_up(why):
    out.write(f'\n[drive_menu: {why}]\n'.encode())
    out.flush()
    os.kill(pid, signal.SIGKILL)
    os.waitpid(pid, 0)
    sys.exit(124)


for prompt, answer in pairs:
    rx = re.compile(prompt.encode())
    end = time.time() + timeout
    while not rx.search(seen):
        if time.time() > end:
            give_up(f'timed out waiting for {prompt!r}')
        if not read_some(0.5):
            give_up(f'program ended while waiting for {prompt!r}')
    seen = b''
    time.sleep(0.2)
    if answer == '^C':
        os.write(fd, b'\x03')
    else:
        os.write(fd, answer.encode() + b'\r')

end = time.time() + timeout
while time.time() < end:
    if not read_some(0.5):
        break
else:
    give_up('program did not end')
_, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status) if hasattr(os, 'waitstatus_to_exitcode') else status >> 8)
