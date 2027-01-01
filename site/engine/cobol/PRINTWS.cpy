      * PRINTWS: what LETTERING works with. Before READ-THE-LETTER, the
      * material says which cell of LETTERS, and where on it, from 0 to
      * 1 across and down, and LETTER-TALL, how high a cell is in the
      * world. LETTER-INK is how much of the pixel is ink.
       01 LETTER-CELL              PIC S9(9) COMP-5.
       01 LETTER-ACROSS            COMP-1.
       01 LETTER-DOWN              COMP-1.
       01 LETTER-TALL              COMP-1.
       01 LETTER-DOTS              COMP-1.
       01 LETTER-INK               COMP-1.
       01 LETTER-ROW-NO            PIC S9(9) COMP-5.
       01 LETTER-COL-NO            PIC S9(9) COMP-5.
       01 LETTER-FX                COMP-1.
       01 LETTER-FY                COMP-1.
       01 LETTER-N1                COMP-1.
       01 LETTER-N2                COMP-1.
       01 LETTER-SOFT              COMP-1.
