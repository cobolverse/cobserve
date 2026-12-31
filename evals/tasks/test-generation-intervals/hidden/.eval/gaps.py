# SPDX-License-Identifier: MIT
from pathlib import Path
import subprocess
p = Path("src/lib/CVTIME.cbl")
original = p.read_text()
assert subprocess.run(["make","unit"]).returncode == 0
try:
    altered = original.replace("WS-I NOT = WS-N + 1","WS-I < WS-N + 1")
    assert original != altered
    p.write_text(altered)
    assert subprocess.run(["make","unit"]).returncode != 0, "internal whitespace accepted"
finally:
    p.write_text(original)
