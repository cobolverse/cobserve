# SPDX-License-Identifier: MIT
"""Drive the COBOL admission code with a fixed linkage record, no open socket or database."""
from pathlib import Path
import subprocess
import tempfile

def admit(cases):
    with tempfile.TemporaryDirectory() as td:
        d = Path(td)
        program = d/"ROUTETEST.cbl"
        program.write_text("""       IDENTIFICATION DIVISION.
       PROGRAM-ID. ROUTETEST.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 REQUEST-BLOCK.
          05 ROUTE-MODE PIC X.
          05 IN-VERB PIC X.
          05 ENDPOINT PIC X(2048).
          05 OPTIONS-IN PIC X(4).
          05 TIME-NOW PIC 9(15).
          05 FROM-SEC PIC 9(10).
          05 TO-SEC PIC 9(10).
          05 PAGE-LIMIT PIC 999.
          05 TRACE-ID PIC X(32).
          05 HTTP-CODE PIC 999.
          05 ACTION-ID PIC X.
          05 RESPONSE-TEXT PIC X(262144).
       01 PARAMS PIC X(6).
       PROCEDURE DIVISION.
           PERFORM FOREVER
               ACCEPT PARAMS ON EXCEPTION EXIT PERFORM END-ACCEPT
               INITIALIZE REQUEST-BLOCK
               MOVE PARAMS(1:1) TO ROUTE-MODE
               MOVE PARAMS(2:1) TO IN-VERB
               MOVE PARAMS(3:4) TO OPTIONS-IN
               MOVE 1 TO PAGE-LIMIT
               IF ROUTE-MODE = "I"
                   MOVE "/v1/traces" TO ENDPOINT
               ELSE
                   MOVE "/api/v1/traces" TO ENDPOINT
               END-IF
               CALL "CVROUTE" USING REQUEST-BLOCK
               DISPLAY HTTP-CODE
           END-PERFORM
           STOP RUN.
""")
        # A request reaching the database in this suite is itself a failure.
        stubs = d/"stubs.c"
        stubs.write_text("#include <stdlib.h>\n" + "".join(
            f"int {name}(void) {{ exit(91); }}\n" for name in ["CVEXEC","CVNEXT","CVMORE","CVSCAN"]))
        exe = d/"admit"
        subprocess.run(["cobc","-x","-static","-Wall","-Werror","-I","src/copy",
                        "-o",str(exe),str(program),"src/app/CVROUTE.cbl","src/lib/CVTIME.cbl","src/lib/CVPOLICY.cbl",str(stubs)],
                       check=True)
        run = subprocess.run([str(exe)],input="".join(c+"\n" for c in cases),text=True,
                             check=True,capture_output=True,timeout=5)
        assert run.stdout.splitlines() == list(cases.values()), (run.stdout,cases)

admit({"IPYY  ":"415","IPYYX ":"415","IPYYY ":"100","IGYYN ":"405",
       "IPNYN ":"401","IPYNN ":"403","IPYYN!":"400","IPYYYA":"400"})
