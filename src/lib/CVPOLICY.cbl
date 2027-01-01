      *> SPDX-License-Identifier: MIT
      *> lib / sentry-ingest: allow only reviewed event dimensions.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. CVPOLICY.
       DATA DIVISION.
       LINKAGE SECTION.
       COPY CVEVENT.
       PROCEDURE DIVISION USING CV-EVENT.
       MAIN-LOGIC.
           PERFORM PROJECT-EVENT
           GOBACK.
       PROJECT-EVENT.
           SET CV-BAD-LEVEL TO TRUE
           IF CV-LEVEL = "debug" OR "info" OR "warning"
               OR "error" OR "fatal"
               SET CV-EVENT-OK TO TRUE
           END-IF
           IF CV-LABEL NOT = "COBOL_ERROR" AND "IO_ERROR"
               AND "JOB_FAILED" AND "JOB_WARNING"
               MOVE "redacted" TO CV-LABEL
           END-IF.
