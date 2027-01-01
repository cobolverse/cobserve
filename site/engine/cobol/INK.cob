       IDENTIFICATION DIVISION.
       PROGRAM-ID. INK.
      *----------------------------------------------------------------
      * The pixel program for letters in the world: ink, lit by every
      * light as the surface under it is and held back by the sun's
      * shadows, or giving off light of its own, as a sign does.
      *----------------------------------------------------------------
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       COPY AMBIENT.
       COPY FILMED.
       01 INK-POWER                COMP-1 VALUE 3.
          88 INK-POWER-RANGE       VALUE 0 THRU 12.
       01 SHADOW-BIAS              COMP-1 VALUE 0.0016.
       LOCAL-STORAGE SECTION.
       COPY SHADING.
       COPY SHADOWWS.
       COPY PRINTWS.
       LINKAGE SECTION.
       COPY SURFACE.
       COPY INKED.
       COPY LETTERS.
       COPY LIGHTS.
       COPY SUNLIGHT.
       COPY SUNPIC.
       01 VIEW-SPREAD              COMP-1.
       01 FRAME.
          05 SCREEN-W              COMP-1.
          05 SCREEN-H              COMP-1.
       01 COLOR-OUT.
          05 OUT-R                 COMP-1.
          05 OUT-G                 COMP-1.
          05 OUT-B                 COMP-1.
          05 OUT-A                 COMP-1.
       PROCEDURE DIVISION USING SPOT FACING INK-OF ON-CELL CELL-SIZE
                                COLOR-OUT.
       MAIN-LINE.
           COMPUTE LETTER-CELL = OC-CELL + 0.5
           MOVE OC-ACROSS TO LETTER-ACROSS
           MOVE OC-DOWN TO LETTER-DOWN
           COMPUTE LETTER-TALL = OC-SIZE * CELL-HIGH / CELL-EM
           PERFORM MEASURE-THE-LETTERS
           PERFORM READ-THE-LETTER
           COMPUTE OUT-A = LETTER-INK * (1 - OC-CLEAR)
           MOVE 0 TO OUT-R OUT-G OUT-B
           IF OUT-A > 0
               PERFORM LIGHT-THE-INK
           END-IF
           GOBACK.

       LIGHT-THE-INK.
           MOVE FACING-X TO SN-X
           MOVE FACING-Y TO SN-Y
           MOVE FACING-Z TO SN-Z
           MOVE IK-R TO ALBEDO-R
           MOVE IK-G TO ALBEDO-G
           MOVE IK-B TO ALBEDO-B
           MOVE 0 TO METALNESS
           MOVE 0.7 TO ROUGHNESS
           MOVE 1 TO OCCLUSION
           COMPUTE GLOW-R = IK-R * IK-GLOW * INK-POWER
           COMPUTE GLOW-G = IK-G * IK-GLOW * INK-POWER
           COMPUTE GLOW-B = IK-B * IK-GLOW * INK-POWER
           PERFORM FIND-THE-SHADOW
           PERFORM LIGHT-THE-SURFACE
           IF FILM-AFTER = 0
               PERFORM DEVELOP-THE-FILM
           END-IF
           MOVE SHADE-R TO OUT-R
           MOVE SHADE-G TO OUT-G
           MOVE SHADE-B TO OUT-B.

      * The sun, the first light, reaches as much as SHADOW says.
       TAKE-THIS-LIGHT.
           MOVE LIGHT-COLOR(LIGHT-NO) TO THIS-COLOR
           IF LIGHT-NO = 1
               COMPUTE LC-R = LC-R * SUN-LIT
               COMPUTE LC-G = LC-G * SUN-LIT
               COMPUTE LC-B = LC-B * SUN-LIT
           END-IF.

       COPY LETTERING.
       COPY SHADOW.
       COPY LIGHTING REPLACING ==PERFORM DEVELOP-THE-FILM== BY
                               ==CONTINUE==
                               ==MOVE LIGHT-COLOR(LIGHT-NO) TO
                               THIS-COLOR== BY
                               ==PERFORM TAKE-THIS-LIGHT==.
