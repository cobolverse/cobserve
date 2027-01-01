# SPDX-License-Identifier: MIT
"""TC-STORE-005 arbitrary precision oracle and malformed time pairs."""
import os, random, re, subprocess
r = random.Random(1729)
M = 2**63 - 1
values = ["", " ", "0", "01", " 1", "1 2", "+1", "1:", "/9", "Z", "9", "99", "1", "10",
          str(2**53+1), str(2**53), str(M+1), str(M), str(M-1), "9"*19, "9"*18]
pairs = [(s,t) for s in values for t in values]
for _ in range(int(os.getenv("PROP_CASES",5000))):
    pairs.append(tuple(str(r.randint(1, M)) if r.randrange(3) else r.choice(values) for _ in range(2)))
def ok(n):
    return re.fullmatch("[1-9][0-9]*",n) and int(n)<=M
def answer(s,t):
    status="10" if not ok(s) else "11" if not ok(t) else "12" if int(s)>int(t) else "00"
    return status + ("%019d" % (int(t)-int(s) if status=="00" else 0))
out=subprocess.run(["build/cvtime"], input="".join(f"{s:19}{t:19}\n" for s,t in pairs),
                   text=True,capture_output=True,check=True,timeout=10).stdout.splitlines()
assert len(out)==len(pairs)
for i, ((s,t), got) in enumerate(zip(pairs,out)):
    assert got==answer(s,t), (i,s,t,got,answer(s,t))
print("Verified",len(pairs),"intervals, seed 1729")
