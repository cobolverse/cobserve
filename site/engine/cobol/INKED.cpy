      * INKED: what INSCRIBE hands INK for every pixel of a letter's
      * cell: its ink, where the pixel is on the cell, from 0 to 1
      * across and down, which cell, how clear, and how tall an em is.
       01 INK-OF.
          05 IK-R                  COMP-1.
          05 IK-G                  COMP-1.
          05 IK-B                  COMP-1.
          05 IK-GLOW               COMP-1.
       01 ON-CELL.
          05 OC-ACROSS             COMP-1.
          05 OC-DOWN               COMP-1.
          05 OC-CELL               COMP-1.
          05 OC-CLEAR              COMP-1.
       01 CELL-SIZE.
          05 OC-SIZE               COMP-1.
