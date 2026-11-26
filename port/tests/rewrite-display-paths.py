#!/usr/bin/env python3
"""Point emuelec-utils' display accesses at a test stub.

The helper reads and writes /proc/msp/disp0 and falls back to
/sys/class/display/mode.  Off-device neither exists, so every access is
redirected to the stub passed on the command line.  The rewrite is textual on
purpose: the helper must stay readable and shellcheck-clean, so it carries no
test hooks of its own.
"""
import pathlib
import sys

source, destination, stub = sys.argv[1], sys.argv[2], sys.argv[3]
text = pathlib.Path(source).read_text()

replacements = [
    # Read the driver state table.
    ("disp_state=$(cat /proc/msp/disp0 2>/dev/null || true)",
     'disp_state=$("%s" read 2>/dev/null || true)' % stub),
    # Send the fmt command.
    ("response=$(printf 'fmt %s\\n' \"${target}\" > /proc/msp/disp0 2>/dev/null || true)",
     'response=$("%s" "fmt ${target}" 2>/dev/null || true)' % stub),
    # Availability probes.
    ("-r /proc/msp/disp0", "-x " + stub),
    ("-w /proc/msp/disp0", "-x " + stub),
    # Force the procfs branch: the sysfs fallback must look absent.
    ("-r /sys/class/display/mode", "-r " + destination + ".no-sysfs"),
    ("-w /sys/class/display/mode", "-w " + destination + ".no-sysfs"),
]

for old, new_text in replacements:
    if old not in text:
        raise SystemExit("rewrite anchor missing: %r" % old)
    text = text.replace(old, new_text)

pathlib.Path(destination).write_text(text)
