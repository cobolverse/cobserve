      *> SPDX-License-Identifier: MIT
      *> tests / trace-store: fixed pair oracle driver.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. CVCHECK.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       COPY CVTIMEREC.
       01 PAIR-IN PIC X(38).
       PROCEDURE DIVISION.
           PERFORM FOREVER
               ACCEPT PAIR-IN
                   ON EXCEPTION EXIT PERFORM
               END-ACCEPT
               MOVE PAIR-IN(1:19) TO CV-START-TEXT
               MOVE PAIR-IN(20:19) TO CV-END-TEXT
               CALL "CVTIME" USING CV-TIME-REC
               DISPLAY CV-STATUS CV-DURATION
           END-PERFORM
           STOP RUN.
