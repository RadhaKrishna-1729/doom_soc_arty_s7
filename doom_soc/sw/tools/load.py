#!/usr/bin/env python3
"""load.py - send a program (and optionally a Doom WAD) to the SoC boot ROM.

    pip install pyserial
    python3 load.py COM5 demo.bin                       # Windows
    python3 load.py /dev/ttyUSB1 doom.bin --wad doom1.wad
    python3 load.py /dev/ttyUSB1 doom.bin --wad doom1.wad --term   # then stay as a terminal

The WAD is stored at 0x8800_0000 as: magic 'WAD!' | length | 8 bytes pad | data.
The program is stored at 0x8000_0000 and started there.
In --term mode, keys you type are sent to the board (the Doom port maps
Enter/Esc/space/e/y/n/w/a/s/d to game keys).
"""
import argparse, struct, sys, time
import serial

PROG_BASE = 0x80000000
WAD_BASE  = 0x88000000
CHUNK     = 32 * 1024

def expect(s, what):
    r = s.read(1)
    if r != what:
        sys.exit(f"loader: expected {what!r}, got {r!r} (is the board in the boot ROM? press RESET)")

def load(s, addr, data, label):
    t0 = time.time()
    for off in range(0, len(data), CHUNK):
        part = data[off:off + CHUNK]
        s.write(b"L" + struct.pack("<II", addr + off, len(part)) + part)
        expect(s, b"K")
        (csum,) = struct.unpack("<I", s.read(4))
        if csum != (sum(part) & 0xFFFFFFFF):
            sys.exit(f"checksum mismatch at 0x{addr + off:08x}")
        done = off + len(part)
        print(f"\r{label}: {done}/{len(data)} bytes  {done / max(time.time() - t0, 1e-3) / 1024:.0f} KB/s",
              end="", flush=True)
    print()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("port")
    ap.add_argument("program")
    ap.add_argument("--wad")
    ap.add_argument("--baud", type=int, default=1_000_000)
    ap.add_argument("--term", action="store_true")
    a = ap.parse_args()

    s = serial.Serial(a.port, a.baud, timeout=5)
    time.sleep(0.1)
    s.reset_input_buffer()
    s.write(b"P"); expect(s, b"K")

    if a.wad:
        wad = open(a.wad, "rb").read()
        load(s, WAD_BASE, struct.pack("<4sI8x", b"WAD!", len(wad)) + wad, "wad")
    prog = open(a.program, "rb").read()
    load(s, PROG_BASE, prog, "program")
    s.write(b"J" + struct.pack("<I", PROG_BASE)); expect(s, b"K")
    print("started at 0x%08x" % PROG_BASE)

    if a.term:
        import threading
        def rx():
            while True:
                d = s.read(s.in_waiting or 1)
                if d: sys.stdout.write(d.decode(errors="replace")); sys.stdout.flush()
        threading.Thread(target=rx, daemon=True).start()
        try:
            import msvcrt                                   # Windows
            while True:
                c = msvcrt.getch()
                s.write(c)
        except ImportError:
            import termios, tty                             # Linux / macOS
            fd = sys.stdin.fileno(); old = termios.tcgetattr(fd)
            try:
                tty.setraw(fd)
                while True:
                    c = sys.stdin.buffer.read(1)
                    if c == b"\x03": break                  # Ctrl-C quits
                    s.write(c)
            finally:
                termios.tcsetattr(fd, termios.TCSADRAIN, old)

if __name__ == "__main__":
    main()
