       IDENTIFICATION DIVISION.
       PROGRAM-ID. ORDER-ACTORS.
      *----------------------------------------------------------------
      * What can be seen through has to be painted from the back to the
      * front, so that each is laid over what is behind it. This finds
      * every actor of CAST that is CLEAR, on the CPU, and puts their
      * rows in ACTOR-ORDER, the furthest from the eye first.
      *
      * It is a card sorter: how near each one is becomes a number of
      * two bytes, and the deck goes through 256 pockets by its low
      * byte, then by its high one. Equals keep the order they had.
      *----------------------------------------------------------------
       DATA DIVISION.
       LOCAL-STORAGE SECTION.
       01 ACTOR-NO                 PIC S9(9) COMP-5.
       01 R                        PIC S9(9) COMP-5.
       01 K                        PIC S9(9) COMP-5.
       01 N                        PIC S9(9) COMP-5.
       01 P                        PIC S9(9) COMP-5.
       01 KEY-NO                   PIC S9(9) COMP-5.
       01 GOES-TO                  PIC S9(9) COMP-5.
       01 ROUND-NO                 PIC S9(4) COMP-5.
       01 HOW-FAR                  COMP-2.
       01 NEAREST                  COMP-2.
       01 FURTHEST                 COMP-2.
       01 STEP-SIZE                COMP-2.
       LINKAGE SECTION.
       COPY CAST.
       01 EYE.
          05 EYE-X                 COMP-2.
          05 EYE-Y                 COMP-2.
          05 EYE-Z                 COMP-2.
       01 COUNTS.
          05 ACTOR-TOTAL           PIC S9(9) COMP-5.
          05 CLEAR-TOTAL           PIC S9(9) COMP-5.
       COPY DECK.
       PROCEDURE DIVISION USING ACTOR-PLACES ACTOR-MORES ACTOR-FORMS
                                ACTOR-ORDER EYE COUNTS DECK POCKETS.
       SORT-THE-DECK.
           PERFORM DEAL-THE-CARDS
           IF CLEAR-TOTAL > 0
               PERFORM NUMBER-THE-CARDS
               PERFORM ONE-ROUND VARYING ROUND-NO FROM 1 BY 1
                       UNTIL ROUND-NO > 2
               PERFORM VARYING N FROM 1 BY 1 UNTIL N > CLEAR-TOTAL
                   COMPUTE R = FUNCTION INTEGER((N - 1) / 1024) + 1
                   COMPUTE K = FUNCTION MOD(N - 1, 1024) + 1
                   MOVE CARD-ROW(1, N) TO ORDER-NO(R, K)
               END-PERFORM
           END-IF
           GOBACK.

      * A card for each clear actor, with how far it is.
       DEAL-THE-CARDS.
           MOVE 0 TO CLEAR-TOTAL FURTHEST
           MOVE 1000000000000 TO NEAREST
           PERFORM VARYING ACTOR-NO FROM 0 BY 1
                   UNTIL ACTOR-NO >= ACTOR-TOTAL
               COMPUTE R = FUNCTION INTEGER(ACTOR-NO / 1024) + 1
               COMPUTE K = FUNCTION MOD(ACTOR-NO, 1024) + 1
               IF FORM-CLEAR(R, K) > 0 AND MORE-SHAPE(R, K) > 0.5
                  AND PLACE-SIZE(R, K) > 0
                   COMPUTE HOW-FAR = FUNCTION SQRT(
                           (PLACE-X(R, K) - EYE-X) ** 2
                         + (PLACE-Y(R, K) - EYE-Y) ** 2
                         + (PLACE-Z(R, K) - EYE-Z) ** 2)
                   ADD 1 TO CLEAR-TOTAL
                   MOVE ACTOR-NO TO CARD-ROW(1, CLEAR-TOTAL)
                   MOVE HOW-FAR TO CARD-FAR(CLEAR-TOTAL)
                   IF HOW-FAR < NEAREST
                       MOVE HOW-FAR TO NEAREST
                   END-IF
                   IF HOW-FAR > FURTHEST
                       MOVE HOW-FAR TO FURTHEST
                   END-IF
               END-IF
           END-PERFORM.

      * From 0 for the furthest to 65535 for the nearest.
       NUMBER-THE-CARDS.
           MOVE 0 TO STEP-SIZE
           IF FURTHEST > NEAREST
               COMPUTE STEP-SIZE = 65535 / (FURTHEST - NEAREST)
           END-IF
           PERFORM VARYING N FROM 1 BY 1 UNTIL N > CLEAR-TOTAL
               COMPUTE CARD-KEY(1, N) = FUNCTION INTEGER(
                       (FURTHEST - CARD-FAR(N)) * STEP-SIZE)
           END-PERFORM.

      * Round 1 sorts from deck 1 to deck 2, and round 2 back again.
       ONE-ROUND.
           PERFORM VARYING P FROM 1 BY 1 UNTIL P > 256
               MOVE 0 TO POCKET(P)
           END-PERFORM
           PERFORM VARYING N FROM 1 BY 1 UNTIL N > CLEAR-TOTAL
               PERFORM WHICH-POCKET
               ADD 1 TO POCKET(P)
           END-PERFORM
      *    where each pocket's cards end up: after all those before it
           MOVE 1 TO GOES-TO
           PERFORM VARYING P FROM 1 BY 1 UNTIL P > 256
               MOVE POCKET(P) TO N
               MOVE GOES-TO TO POCKET(P)
               ADD N TO GOES-TO
           END-PERFORM
           PERFORM VARYING N FROM 1 BY 1 UNTIL N > CLEAR-TOTAL
               PERFORM WHICH-POCKET
               MOVE POCKET(P) TO GOES-TO
               ADD 1 TO POCKET(P)
               MOVE CARD-KEY(ROUND-NO, N)
                 TO CARD-KEY(3 - ROUND-NO, GOES-TO)
               MOVE CARD-ROW(ROUND-NO, N)
                 TO CARD-ROW(3 - ROUND-NO, GOES-TO)
           END-PERFORM.

       WHICH-POCKET.
           MOVE CARD-KEY(ROUND-NO, N) TO KEY-NO
           COMPUTE P = FUNCTION INTEGER(KEY-NO / 256)
           IF ROUND-NO = 1
               COMPUTE P = KEY-NO - P * 256
           END-IF
           ADD 1 TO P.
