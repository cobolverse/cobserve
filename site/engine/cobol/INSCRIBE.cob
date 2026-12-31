       IDENTIFICATION DIVISION.
       PROGRAM-ID. INSCRIBE.
      *----------------------------------------------------------------
      * The vertex program for letters in the world: CALLed six times
      * for each row of PRINTED, a corner of the letter's cell each
      * time. The cell stands on its line, which is turned and put in
      * its place. Its depth is taken a little nearer to the eye than
      * it is, two parts in a thousand of the way, so that a word lies
      * on a surface and doesn't sink into it.
      *----------------------------------------------------------------
       DATA DIVISION.
       LOCAL-STORAGE SECTION.
       01 ROW-NO                   PIC S9(9) COMP-5.
       01 COL-NO                   PIC S9(9) COMP-5.
       01 CORNER-NO                PIC S9(9) COMP-5.
       01 PLACE-IN.
          05 AT-X                  COMP-1.
          05 AT-Y                  COMP-1.
          05 AT-Z                  COMP-1.
          05 AT-SIZE               COMP-1.
       01 TURN-IN.
          05 QX                    COMP-1.
          05 QY                    COMP-1.
          05 QZ                    COMP-1.
          05 QW                    COMP-1.
       01 INK-IN.
          05 II-R                  COMP-1.
          05 II-G                  COMP-1.
          05 II-B                  COMP-1.
          05 II-GLOW               COMP-1.
       01 CELL-IN.
          05 CI-CELL               COMP-1.
          05 CI-ALONG              COMP-1.
          05 CI-UP                 COMP-1.
          05 CI-CLEAR              COMP-1.
       01 WAY.
          05 WX                    COMP-1.
          05 WY                    COMP-1.
          05 WZ                    COMP-1.
       01 ONCE.
          05 CX                    COMP-1.
          05 CY                    COMP-1.
          05 CZ                    COMP-1.
       01 TURNED.
          05 TX                    COMP-1.
          05 TY                    COMP-1.
          05 TZ                    COMP-1.
       01 A                        COMP-1.
       01 B                        COMP-1.
       01 PULLED.
          05 PL-X                  COMP-1.
          05 PL-Y                  COMP-1.
          05 PL-Z                  COMP-1.
       01 PULLED-Z                 COMP-1.
       01 PULLED-W                 COMP-1.
       LINKAGE SECTION.
       01 VERTEX.
          05 VERTEX-NO             PIC S9(9) COMP-5.
          05 INSTANCE-NO           PIC S9(9) COMP-5.
       COPY PRINTED.
       COPY LETTERS.
       COPY GPU.
       01 EYE.
          05 EYE-X                 COMP-1.
          05 EYE-Y                 COMP-1.
          05 EYE-Z                 COMP-1.
       01 PLACE.
          05 CLIP-X                COMP-1.
          05 CLIP-Y                COMP-1.
          05 CLIP-Z                COMP-1.
          05 CLIP-W                COMP-1.
       COPY SURFACE.
       COPY INKED.
       PROCEDURE DIVISION USING VERTEX PLACE SPOT FACING INK-OF ON-CELL
                                CELL-SIZE.
       MAIN-LINE.
           COMPUTE ROW-NO = INSTANCE-NO / 1024 + 1
           COMPUTE COL-NO = FUNCTION MOD(INSTANCE-NO, 1024) + 1
           MOVE PP-CELL(ROW-NO, COL-NO) TO PLACE-IN
           MOVE PT-CELL(ROW-NO, COL-NO) TO TURN-IN
           MOVE PI-CELL(ROW-NO, COL-NO) TO INK-IN
           MOVE PC-CELL(ROW-NO, COL-NO) TO CELL-IN
           PERFORM WHICH-CORNER
           PERFORM INTO-THE-WORLD
           PERFORM ONTO-THE-SCREEN
           MOVE II-R TO IK-R
           MOVE II-G TO IK-G
           MOVE II-B TO IK-B
           MOVE II-GLOW TO IK-GLOW
           MOVE A TO OC-ACROSS
           COMPUTE OC-DOWN = 1 - B
           MOVE CI-CELL TO OC-CELL
           MOVE CI-CLEAR TO OC-CLEAR
           GOBACK.

      * Two triangles, anticlockwise as the letter is read.
       WHICH-CORNER.
           MOVE VERTEX-NO TO CORNER-NO
           MOVE 0 TO A B
           IF CORNER-NO = 1 OR CORNER-NO = 2 OR CORNER-NO = 4
               MOVE 1 TO A
           END-IF
           IF CORNER-NO = 2 OR CORNER-NO = 4 OR CORNER-NO = 5
               MOVE 1 TO B
           END-IF.

       INTO-THE-WORLD.
           COMPUTE WX = CI-ALONG + A * CELL-WIDE / CELL-EM
           COMPUTE WY = CI-UP + (CELL-BASE - (1 - B) * CELL-HIGH)
                      / CELL-EM
           MOVE 0 TO WZ
           PERFORM TURN-THE-WAY
           COMPUTE SPOT-X = AT-X + TX * AT-SIZE
           COMPUTE SPOT-Y = AT-Y + TY * AT-SIZE
           COMPUTE SPOT-Z = AT-Z + TZ * AT-SIZE
           MOVE AT-SIZE TO OC-SIZE
           MOVE 0 TO WX WY
           MOVE 1 TO WZ
           PERFORM TURN-THE-WAY
           MOVE TX TO FACING-X
           MOVE TY TO FACING-Y
           MOVE TZ TO FACING-Z.

       TURN-THE-WAY.
           COMPUTE CX = QY * WZ - QZ * WY + QW * WX
           COMPUTE CY = QZ * WX - QX * WZ + QW * WY
           COMPUTE CZ = QX * WY - QY * WX + QW * WZ
           COMPUTE TX = WX + 2 * (QY * CZ - QZ * CY)
           COMPUTE TY = WY + 2 * (QZ * CX - QX * CZ)
           COMPUTE TZ = WZ + 2 * (QX * CY - QY * CX).

       ONTO-THE-SCREEN.
           COMPUTE CLIP-X = VIEW-X(1) * SPOT-X + VIEW-X(2) * SPOT-Y
                          + VIEW-X(3) * SPOT-Z + VIEW-X(4)
           COMPUTE CLIP-Y = VIEW-Y(1) * SPOT-X + VIEW-Y(2) * SPOT-Y
                          + VIEW-Y(3) * SPOT-Z + VIEW-Y(4)
           COMPUTE CLIP-W = VIEW-W(1) * SPOT-X + VIEW-W(2) * SPOT-Y
                          + VIEW-W(3) * SPOT-Z + VIEW-W(4)
           COMPUTE PL-X = SPOT-X + (EYE-X - SPOT-X) * 0.002
           COMPUTE PL-Y = SPOT-Y + (EYE-Y - SPOT-Y) * 0.002
           COMPUTE PL-Z = SPOT-Z + (EYE-Z - SPOT-Z) * 0.002
           COMPUTE PULLED-Z = VIEW-Z(1) * PL-X + VIEW-Z(2) * PL-Y
                            + VIEW-Z(3) * PL-Z + VIEW-Z(4)
           COMPUTE PULLED-W = VIEW-W(1) * PL-X + VIEW-W(2) * PL-Y
                            + VIEW-W(3) * PL-Z + VIEW-W(4)
      *    Behind the eye, it is cut off as anything else is.
           IF CLIP-W > 0 AND PULLED-W > 0
               COMPUTE CLIP-Z = PULLED-Z * CLIP-W / PULLED-W
           ELSE
               COMPUTE CLIP-Z = VIEW-Z(1) * SPOT-X + VIEW-Z(2) * SPOT-Y
                              + VIEW-Z(3) * SPOT-Z + VIEW-Z(4)
           END-IF.
