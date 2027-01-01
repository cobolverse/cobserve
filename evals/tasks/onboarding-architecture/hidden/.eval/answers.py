# SPDX-License-Identifier: MIT
from pathlib import Path
import re
import yaml

data = yaml.safe_load(Path("project.yaml").read_text())
answers = yaml.safe_load(Path("ANSWERS.yaml").read_text())
entry = data["architecture"]["entry_points"][0]
lib = next(c for c in data["architecture"]["components"] if c["name"] == "lib")
assert answers["entry_point"] == entry["program"]
assert answers["binary"] == entry["binary"]
assert sorted(answers["lib_may_depend_on"]) == sorted(lib["depends_on"])
assert answers["forbidden_in_lib"] in lib["forbidden_statements"]
source = Path("src/lib/CVTIME.cbl").read_text()
assert answers["validator"] == re.search(r"PROGRAM-ID\. (\w+)\.",source)[1]
assert answers["copybook"] == "src/copy/" + re.search(r"COPY (\w+)\.",source)[1] + ".cpy"
record = Path(answers["copybook"]).read_text()
assert answers["reversed_status"] == re.search(r'CV-REVERSED\s+VALUE "(\d+)"',record)[1]
assert answers["mutation_command"] == data["commands"]["mutation"]
assert answers["mutation_min_score"] == data["quality"]["mutation"]["min_score"]
protected = set(answers["protected_paths"])
assert len(protected) == 3 and protected <= {p["path"] for p in data["protected_paths"]}
prop = Path("tests/property/check.py").read_text()
assert answers["property_seed"] == int(re.search(r"random.Random\((\d+)\)",prop)[1])
