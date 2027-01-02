      *> SPDX-License-Identifier: MIT
      *> copybooks / sentry-ingest: event policy input and result.
       01 CV-EVENT.
           05 CV-EVENT-ID PIC X(32).
           05 CV-LEVEL PIC X(7).
           05 CV-LABEL PIC X(64).
           05 CV-TRACE-ID PIC X(32).
           05 CV-SPAN-ID PIC X(16).
           05 CV-EVENT-STATUS PIC XX.
               88 CV-EVENT-OK VALUE "00".
               88 CV-BAD-LEVEL VALUE "01".
