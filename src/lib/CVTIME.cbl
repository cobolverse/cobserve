      *> SPDX-License-Identifier: MIT
      *> lib / trace-store: exact signed-BIGINT intervals.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. CVTIME.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 WS-TEXT PIC X(19).
       01 WS-N PIC 99.
       01 WS-I PIC 99.
       01 WS-VALUE PIC X(19).
       01 WS-START PIC X(19).
       01 WS-VALID PIC 9.
       01 WS-L PIC 9.
       01 WS-R PIC 9.
       01 WS-D PIC S99.
       01 WS-B PIC 9.
       LINKAGE SECTION.
       COPY CVTIMEREC.
       PROCEDURE DIVISION USING CV-TIME-REC.
       MAIN-LOGIC.
           PERFORM VALIDATE-TIMES
           GOBACK.
       VALIDATE-TIMES.
           MOVE ZEROES TO CV-DURATION
           SET CV-BAD-START TO TRUE
           MOVE CV-START-TEXT TO WS-TEXT
           PERFORM PARSE-TIME
           IF WS-VALUE = ZEROES EXIT PARAGRAPH END-IF
           MOVE WS-VALUE TO WS-START
           SET CV-BAD-END TO TRUE
           MOVE CV-END-TEXT TO WS-TEXT
           PERFORM PARSE-TIME
           IF WS-VALUE = ZEROES EXIT PARAGRAPH END-IF
           IF WS-VALUE < WS-START
               SET CV-REVERSED TO TRUE
           ELSE
               SET CV-OK TO TRUE
               PERFORM SUBTRACT-TIMES
           END-IF.
       PARSE-TIME.
           MOVE ZEROES TO WS-VALUE
           MOVE 0 TO WS-N
           MOVE 1 TO WS-VALID
           PERFORM VARYING WS-I FROM 1 BY 1 UNTIL WS-I > 19
               IF WS-TEXT(WS-I:1) NOT = SPACE
                   IF WS-TEXT(WS-I:1) < "0" OR
                       WS-TEXT(WS-I:1) > "9" OR
                       WS-I NOT = WS-N + 1
                       MOVE 0 TO WS-VALID
                   END-IF
                   MOVE WS-I TO WS-N
               END-IF
           END-PERFORM
           IF WS-N > 0 AND WS-VALID = 1 AND WS-TEXT(1:1)
               NOT = "0" AND (WS-N < 19 OR WS-TEXT
               NOT > "9223372036854775807")
               MOVE WS-TEXT(1:WS-N) TO WS-VALUE(20 - WS-N:WS-N)
           END-IF.
       SUBTRACT-TIMES.
           MOVE ZERO TO WS-B
           PERFORM VARYING WS-I FROM 19 BY -1 UNTIL WS-I = 0
               MOVE WS-VALUE(WS-I:1) TO WS-L
               MOVE WS-START(WS-I:1) TO WS-R
               COMPUTE WS-D = WS-L - WS-R - WS-B
               IF WS-D < 0
                   ADD 10 TO WS-D
                   MOVE 1 TO WS-B
               ELSE
                   MOVE 0 TO WS-B
               END-IF
               MOVE WS-D TO WS-L
               MOVE WS-L TO CV-DURATION(WS-I:1)
           END-PERFORM.
