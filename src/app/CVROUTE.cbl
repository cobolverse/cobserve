      *> SPDX-License-Identifier: MIT
      *> app / trace-store: admission, dispatch and query results.
       IDENTIFICATION DIVISION.
       PROGRAM-ID. CVROUTE.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       COPY CVTIMEREC.
       COPY CVEVENT.
       01 WS-LAST PIC 9(15) VALUE ZERO.
       01 WS-CREDIT PIC 9(5) VALUE 2000.
       01 WS-SQL PIC X(2048).
       01 WS-ROW.
           05 WS-ITEM PIC X(2048).
           05 WS-KEY PIC X(50).
           05 WS-START PIC X(19).
           05 WS-END PIC X(19).
       01 WS-P PIC 9(6).
       01 WS-N PIC 999.
       01 WS-I PIC 99.
       01 WS-DURATION PIC Z(18)9.
       LINKAGE SECTION.
       01 LK-REQUEST.
           05 LK-MODE PIC X.
           05 LK-METHOD PIC X.
           05 LK-PATH PIC X(2048).
           05 LK-AUTH PIC X.
           05 LK-ORIGIN PIC X.
           05 LK-MEDIA PIC X.
           05 LK-QUERY PIC X.
           05 LK-NOW PIC 9(15).
           05 LK-LOW PIC 9(10).
           05 LK-HIGH PIC 9(10).
           05 LK-LIMIT PIC 999.
           05 LK-ID PIC X(32).
           05 LK-CODE PIC 999.
           05 LK-ACTION PIC X.
           05 LK-REPLY PIC X(262144).
       PROCEDURE DIVISION USING LK-REQUEST.
       MAIN-LOGIC.
           MOVE 404 TO LK-CODE
           EVALUATE TRUE
               WHEN LK-PATH = "/live" MOVE "L" TO LK-ACTION
               WHEN LK-PATH = "/ready" MOVE "R" TO LK-ACTION
               WHEN LK-MODE = "X" AND LK-PATH = "/envelope"
                   MOVE "I" TO LK-ACTION
               WHEN LK-MODE = "Q" AND LK-PATH = "/api/v1/events"
                   MOVE "A" TO LK-ACTION
               WHEN LK-MODE = "Q" AND
                   LK-PATH(1:15) = "/api/v1/events/"
                   MOVE "D" TO LK-ACTION
                   MOVE LK-PATH(16:32) TO LK-ID
               WHEN LK-MODE = "I" AND LK-PATH = "/v1/traces"
                   MOVE "I" TO LK-ACTION
               WHEN LK-MODE = "Q" AND LK-PATH = "/"
                   MOVE "H" TO LK-ACTION
               WHEN LK-MODE = "Q" AND LK-PATH = "/api/v1/traces"
                   MOVE "S" TO LK-ACTION
               WHEN LK-MODE = "Q" AND
                   LK-PATH(1:15) = "/api/v1/traces/"
                   MOVE "T" TO LK-ACTION
                   MOVE LK-PATH(16:32) TO LK-ID
               WHEN OTHER GOBACK
           END-EVALUATE
           IF LK-ACTION NOT = "L" AND "R"
               PERFORM THROTTLE
               IF LK-CODE = 429 GOBACK END-IF
           END-IF
           IF (LK-ACTION = "I" AND LK-METHOD NOT = "P") OR
               (LK-ACTION NOT = "I" AND LK-METHOD NOT = "G")
               MOVE 405 TO LK-CODE
               GOBACK
           END-IF
           MOVE 200 TO LK-CODE
           EVALUATE LK-ACTION
               WHEN "L" WHEN "H" GOBACK
               WHEN "R"
                   MOVE "SELECT 1 WHERE cv.ready()" TO WS-SQL
                   IF LK-MODE = "X"
                       MOVE SPACES TO WS-SQL
                       STRING
                           "SELECT 1 WHERE cv.sentry_ready()"
                           INTO WS-SQL
                       END-STRING
                   END-IF
                   PERFORM EXECUTE-QUERY
                   GOBACK
           END-EVALUATE
           EVALUATE TRUE
               WHEN LK-AUTH NOT = "Y" MOVE 401 TO LK-CODE
               WHEN LK-ORIGIN NOT = "Y" MOVE 403 TO LK-CODE
               WHEN LK-QUERY = "!" MOVE 400 TO LK-CODE
               WHEN LK-ACTION = "I"
                   EVALUATE TRUE
                       WHEN LK-MEDIA NOT = "Y"
                           MOVE 415 TO LK-CODE
                       WHEN LK-QUERY NOT = SPACE
                           MOVE 400 TO LK-CODE
                       WHEN OTHER
                           MOVE 100 TO LK-CODE
                   END-EVALUATE
               WHEN LK-LIMIT < 1 OR LK-LIMIT > 100
                   MOVE 400 TO LK-CODE
               WHEN LK-ACTION = "S" OR "A" PERFORM SEARCH-TRACES
               WHEN OTHER PERFORM LOAD-SPANS
           END-EVALUATE
           GOBACK.
       ENTRY "CVPOST" USING LK-REQUEST.
           MOVE "SELECT cv.ingest($1,$2,$3)" TO WS-SQL
           MOVE 200 TO LK-CODE
           IF LK-MODE = "X"
               CALL STATIC "CVSCAN" USING CV-EVENT LK-CODE
               IF LK-CODE NOT = 200 GOBACK END-IF
               CALL "CVPOLICY" USING CV-EVENT
               IF NOT CV-EVENT-OK
                   MOVE 400 TO LK-CODE
                   GOBACK
               END-IF
               MOVE SPACES TO WS-SQL
               STRING "SELECT cv.record_event($1,$2,$3,$4,"
                   "$5,$6)" INTO WS-SQL
               END-STRING
               STRING '{"id":"' CV-EVENT-ID '"}' INTO LK-REPLY
           ELSE
               MOVE "{}" TO LK-REPLY
           END-IF
           PERFORM EXECUTE-QUERY
           GOBACK.
       THROTTLE.
           IF LK-NOW - WS-LAST >= 2000
               MOVE 2000 TO WS-CREDIT
           ELSE
               COMPUTE WS-CREDIT = FUNCTION MIN(2000,
                   WS-CREDIT + LK-NOW - WS-LAST)
           END-IF
           MOVE LK-NOW TO WS-LAST
           IF WS-CREDIT < 50
               MOVE 429 TO LK-CODE
           ELSE
               SUBTRACT 50 FROM WS-CREDIT
           END-IF.
       SEARCH-TRACES.
           IF LK-QUERY NOT = "S" OR LK-LOW = 0 OR
               LK-HIGH <= LK-LOW OR LK-HIGH > 9223372036 OR
               LK-HIGH - LK-LOW > 86400
               MOVE 400 TO LK-CODE
               EXIT PARAGRAPH
           END-IF
           MOVE SPACES TO WS-SQL
           IF LK-ACTION = "A"
               STRING
                   "SELECT item,us||'.'||encode(event_id,'hex') "
                   "FROM cv.visible_events WHERE "
                   "received>=to_timestamp($1::bigint) AND "
                   "received<to_timestamp($2::bigint) AND "
                   "($3::text IS NULL OR level=$3) AND "
                   "($4::text IS NULL OR (us,event_id)<("
                   "split_part($4,'.',1)::bigint,"
                   "decode(split_part($4,'.',2),'hex'))) "
                   "ORDER BY received DESC,event_id DESC "
                   "LIMIT ($5::int+1)" INTO WS-SQL
               END-STRING
               PERFORM FETCH-PAGE
               EXIT PARAGRAPH
           END-IF
           STRING
               "SELECT json_build_object('traceId',"
               "encode(trace,'hex'),'startNs',min(start_ns)"
               "::text,'endNs',max(end_ns)::text,'spanCount',"
               "count(*),'errorCount',count(*) FILTER (WHERE "
               "status=2)),encode(trace,'hex') FROM cv.visible "
               "WHERE received>=to_timestamp($1::bigint) AND "
               "received<to_timestamp($2::bigint) AND "
               "($3::text IS NULL OR service=$3) AND "
               "($4::text IS NULL OR trace<decode($4,'hex')) "
               "GROUP BY trace ORDER BY trace DESC LIMIT "
               "($5::int+1)" INTO WS-SQL
           END-STRING
           PERFORM FETCH-PAGE.
       LOAD-SPANS.
           IF LK-QUERY = "S" OR LK-PATH(48:) NOT = SPACES
               OR LK-ID = ZEROES
               MOVE 400 TO LK-CODE
               EXIT PARAGRAPH
           END-IF
           PERFORM VARYING WS-I FROM 1 BY 1 UNTIL WS-I > 32
               IF LK-ID(WS-I:1) IS NOT NUMERIC AND
                   (LK-ID(WS-I:1) < "a" OR LK-ID(WS-I:1) > "f")
                   MOVE 400 TO LK-CODE
                   EXIT PARAGRAPH
               END-IF
           END-PERFORM
           MOVE SPACES TO WS-SQL
           IF LK-ACTION = "D"
               IF LK-QUERY NOT = SPACE
                   MOVE 400 TO LK-CODE
                   EXIT PARAGRAPH
               END-IF
               STRING "SELECT item FROM cv.visible_events "
                   "WHERE event_id=decode($1,'hex')"
                   INTO WS-SQL
               END-STRING
               PERFORM EXECUTE-QUERY
               IF LK-CODE = 200
                   CALL STATIC "CVNEXT" USING WS-ROW
                   MOVE WS-ITEM TO LK-REPLY
               END-IF
               EXIT PARAGRAPH
           END-IF
           STRING
               "SELECT json_build_object('traceId',$1::text,"
               "'spanId',encode(span,'hex'),'parentSpanId',"
               "encode(parent,'hex'),'name',name,'service',"
               "service,'scope',scope,'version',version,"
               "'startNs',start_ns::text,'endNs',end_ns::text,"
               "'kind',kind,'status',status,'flags',flags),"
               "start_ns||'.'||encode(span,'hex'),start_ns,"
               "end_ns FROM cv.visible WHERE trace=decode($1,"
               "'hex') AND ($2::bigint IS NULL OR (start_ns,"
               "span)>($2::bigint,decode($3,'hex'))) ORDER BY "
               "start_ns,span LIMIT ($4::int+1)" INTO WS-SQL
           END-STRING
           PERFORM FETCH-PAGE
           IF LK-CODE = 200 AND WS-N = 0
               MOVE "SELECT 1 FROM cv.visible WHERE trace = "
                   TO WS-SQL
               MOVE "decode($1,'hex') LIMIT 1" TO WS-SQL(40:)
               MOVE "E" TO LK-ACTION
               PERFORM EXECUTE-QUERY
           END-IF.
       EXECUTE-QUERY.
           CALL STATIC "CVEXEC" USING WS-SQL LK-CODE CV-EVENT.
       FETCH-PAGE.
           PERFORM EXECUTE-QUERY
           IF LK-CODE NOT = 200 EXIT PARAGRAPH END-IF
           MOVE 1 TO WS-P
           MOVE 0 TO WS-N
           STRING '{"items":[' INTO LK-REPLY POINTER WS-P
           PERFORM UNTIL WS-N >= LK-LIMIT
               CALL STATIC "CVNEXT" USING WS-ROW
               IF RETURN-CODE NOT = 0 EXIT PERFORM END-IF
               IF WS-N > 0
                   STRING "," INTO LK-REPLY POINTER WS-P
               END-IF
               ADD 1 TO WS-N
               IF LK-ACTION = "T"
                   MOVE WS-START TO CV-START-TEXT
                   MOVE WS-END TO CV-END-TEXT
                   CALL "CVTIME" USING CV-TIME-REC
                   IF NOT CV-OK
                       MOVE 503 TO LK-CODE
                       EXIT PARAGRAPH
                   END-IF
                   MOVE FUNCTION NUMVAL(CV-DURATION)
                       TO WS-DURATION
                   STRING WS-ITEM(1:FUNCTION LENGTH(
                       FUNCTION TRIM(WS-ITEM)) - 1)
                       ',"durationNs":"'
                       FUNCTION TRIM(WS-DURATION) '"}'
                       INTO LK-REPLY POINTER WS-P
               ELSE
                   STRING FUNCTION TRIM(WS-ITEM)
                       INTO LK-REPLY POINTER WS-P
               END-IF
           END-PERFORM
           STRING '],"next":' INTO LK-REPLY POINTER WS-P
           CALL STATIC "CVMORE" USING WS-ROW
           IF RETURN-CODE = 0
               STRING '"' FUNCTION TRIM(WS-KEY) '"}'
                   INTO LK-REPLY POINTER WS-P
           ELSE
               STRING "null}" INTO LK-REPLY POINTER WS-P
           END-IF.
