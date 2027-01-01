      *> SPDX-License-Identifier: MIT
      *> app / trace-store: independent role processes.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. COBSERVE.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 WS-COUNT PIC 9(5).
       01 WS-SESSION.
           05 WS-MODE PIC X(128).
           05 FILLER PIC X(264144).
       PROCEDURE DIVISION.
       MAIN-LOGIC.
           ACCEPT WS-COUNT FROM ARGUMENT-NUMBER
           IF WS-COUNT = 1
               ACCEPT WS-MODE FROM ARGUMENT-VALUE
               IF WS-MODE = "read" OR "ingest" OR "sentry"
                   CALL STATIC "CVSERVE" USING WS-SESSION
                   GOBACK
               END-IF
           END-IF
           MOVE 2 TO RETURN-CODE
           GOBACK.
