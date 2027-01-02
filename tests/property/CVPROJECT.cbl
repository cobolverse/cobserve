      *> SPDX-License-Identifier: MIT
      *> tests / sentry-ingest: projection across the CALL boundary.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. CVPROJECT.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       COPY CVEVENT.
       01 VECTOR-IN PIC X(71).
       PROCEDURE DIVISION.
           PERFORM FOREVER
               ACCEPT VECTOR-IN
                   ON EXCEPTION EXIT PERFORM
               END-ACCEPT
               MOVE VECTOR-IN(1:7) TO CV-LEVEL
               MOVE VECTOR-IN(8:64) TO CV-LABEL
               CALL "CVPOLICY" USING CV-EVENT
               DISPLAY CV-EVENT-STATUS CV-LABEL
           END-PERFORM
           STOP RUN.
