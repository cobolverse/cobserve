      *> SPDX-License-Identifier: MIT
      *> copybooks / trace-store: decimal interval.
       01  CV-TIME-REC.
           05 CV-START-TEXT         PIC X(19).
           05 CV-END-TEXT           PIC X(19).
           05 CV-DURATION           PIC X(19).
           05 CV-STATUS             PIC X(2).
              88 CV-OK              VALUE "00".
              88 CV-BAD-START       VALUE "10".
              88 CV-BAD-END         VALUE "11".
              88 CV-REVERSED        VALUE "12".
