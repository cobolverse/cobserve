      * LETTERING: letters on a surface, for any material. COPY it at
      * the end of the PROCEDURE DIVISION, with PRINTWS in LOCAL-
      * STORAGE, and LETTERS, SURFACE, LIGHTS, VIEW-SPREAD and FRAME
      * (SCREEN-H) in LINKAGE. MEASURE-THE-LETTERS once for a pixel,
      * then READ-THE-LETTER for each letter that may be there.
      *
      * How many dots of the sheet there are to a pixel, from how far
      * the surface is and how tall a cell is on it. Close by, letters
      * are sharp. From far off, they go soft and then grey.
       MEASURE-THE-LETTERS.
           COMPUTE LETTER-DOTS = FUNCTION SQRT((EYE-X - SPOT-X) ** 2
                   + (EYE-Y - SPOT-Y) ** 2 + (EYE-Z - SPOT-Z) ** 2)
                   * VIEW-SPREAD / SCREEN-H * CELL-HIGH / LETTER-TALL.

      * The four nearest dots, blended. The sheet goes from 0 to 1 over
      * sixteen dots, half way at the edge of the ink.
       READ-THE-LETTER.
           MOVE 0 TO LETTER-INK
           IF LETTER-ACROSS > 0 AND LETTER-ACROSS < 1
              AND LETTER-DOWN > 0 AND LETTER-DOWN < 1
               COMPUTE LETTER-FX = FUNCTION MAX(0, FUNCTION MIN(
                       CELL-WIDE - 1.01, LETTER-ACROSS * CELL-WIDE
                       - 0.5))
               COMPUTE LETTER-FY = FUNCTION MAX(0, FUNCTION MIN(
                       CELL-HIGH - 1.01, LETTER-DOWN * CELL-HIGH
                       - 0.5))
               COMPUTE LETTER-COL-NO = FUNCTION INTEGER(LETTER-FX)
               COMPUTE LETTER-ROW-NO = FUNCTION INTEGER(LETTER-FY)
               COMPUTE LETTER-FX = LETTER-FX - LETTER-COL-NO
               COMPUTE LETTER-FY = LETTER-FY - LETTER-ROW-NO
               COMPUTE LETTER-COL-NO = LETTER-COL-NO + 1 + CELL-WIDE
                       * FUNCTION MOD(LETTER-CELL, CELLS-ACROSS)
               COMPUTE LETTER-ROW-NO = LETTER-ROW-NO + 1 + CELL-HIGH
                       * FUNCTION INTEGER(LETTER-CELL / CELLS-ACROSS)
               COMPUTE LETTER-N1 = (1 - LETTER-FX)
                       * NEAR-INK(LETTER-ROW-NO, LETTER-COL-NO)
                       + LETTER-FX
                       * NEAR-INK(LETTER-ROW-NO, LETTER-COL-NO + 1)
               ADD 1 TO LETTER-ROW-NO
               COMPUTE LETTER-N2 = (1 - LETTER-FX)
                       * NEAR-INK(LETTER-ROW-NO, LETTER-COL-NO)
                       + LETTER-FX
                       * NEAR-INK(LETTER-ROW-NO, LETTER-COL-NO + 1)
               COMPUTE LETTER-SOFT = FUNCTION MIN(0.9, FUNCTION MAX(
                       0.01, LETTER-DOTS * 0.0625))
               COMPUTE LETTER-INK = FUNCTION MAX(0, FUNCTION MIN(1,
                       (LETTER-N1 * (1 - LETTER-FY) + LETTER-N2
                       * LETTER-FY - 0.5) / LETTER-SOFT + 0.5))
           END-IF.
