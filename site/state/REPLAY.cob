      *> SPDX-License-Identifier: MIT
      *> pages. Resolve a cursor in units of one millionth of a trace.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. REPLAY.
       DATA DIVISION.
       LINKAGE SECTION.
       01 PLAYHEAD.
           05 TICK-NOW PIC S9(9) COMP-5.
           05 START-AT PIC S9(9) COMP-5.
           05 STOP-AT PIC S9(9) COMP-5.
           05 PHASE-ID PIC S9(9) COMP-5.
           05 POSITION-PCT PIC S9(9) COMP-5.
       PROCEDURE DIVISION USING PLAYHEAD.
       FIND-POSITION.
           MOVE 0 TO PHASE-ID POSITION-PCT
           IF TICK-NOW >= START-AT
               IF TICK-NOW >= STOP-AT
                   MOVE 2 TO PHASE-ID
                   MOVE 100 TO POSITION-PCT
               ELSE
                   MOVE 1 TO PHASE-ID
                   COMPUTE POSITION-PCT =
                       (TICK-NOW - START-AT) * 100 /
                       (STOP-AT - START-AT)
               END-IF
           END-IF
           GOBACK.
