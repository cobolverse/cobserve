-- SPDX-License-Identifier: MIT
-- Single-tenant installation into a dedicated database.
DO $$
DECLARE n text;
BEGIN
  FOREACH n IN ARRAY ARRAY['cv_owner','cv_writer','cv_ingest','cv_read','cv_ops'] LOOP
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname=n) THEN
      EXECUTE format('CREATE ROLE %I %s',n,CASE WHEN n IN ('cv_read','cv_ingest','cv_ops') THEN 'LOGIN' ELSE 'NOLOGIN' END);
    END IF;
  END LOOP;
END $$;
CREATE SCHEMA cv AUTHORIZATION cv_owner;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
SET LOCAL ROLE cv_owner;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
CREATE TABLE cv.retention(days int NOT NULL CHECK(days BETWEEN 1 AND 30));
INSERT INTO cv.retention VALUES(7);
CREATE TABLE cv.claims(trace bytea,span bytea,day date NOT NULL,PRIMARY KEY(trace,span));
CREATE INDEX ON cv.claims(day);
CREATE TABLE cv.stats(day date PRIMARY KEY,received bigint NOT NULL,duplicates bigint NOT NULL);
CREATE TABLE cv.days(day date PRIMARY KEY);
CREATE TABLE cv.spans(
 day date NOT NULL, received timestamptz NOT NULL,
 trace bytea NOT NULL CHECK(octet_length(trace)=16),
 span bytea NOT NULL CHECK(octet_length(span)=8),
 parent bytea CHECK(octet_length(parent)=8),
 service varchar(128) NOT NULL, scope varchar(128), version varchar(128), name varchar(128) NOT NULL,
 start_ns bigint NOT NULL CHECK(start_ns>0), end_ns bigint NOT NULL CHECK(end_ns>=start_ns),
 kind smallint NOT NULL CHECK(kind BETWEEN 0 AND 5),
 status smallint NOT NULL CHECK(status BETWEEN 0 AND 2),
 flags bigint NOT NULL CHECK(flags BETWEEN 0 AND 4294967295),
 PRIMARY KEY(day,trace,span)) PARTITION BY RANGE(day);
CREATE INDEX ON cv.spans(trace,start_ns,span);
CREATE INDEX ON cv.spans(service,received,trace);
CREATE INDEX ON cv.spans USING brin(received);
CREATE VIEW cv.visible WITH (security_barrier=true) AS
 SELECT * FROM cv.spans WHERE day>=(now() AT TIME ZONE 'UTC')::date-(SELECT days-1 FROM cv.retention);
CREATE FUNCTION cv.maintain(keep int,apply boolean,confirm boolean) RETURNS date[]
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
DECLARE today date=(now() AT TIME ZONE 'UTC')::date; expired date[]; d date; current_days int;
BEGIN
 PERFORM pg_advisory_xact_lock(9876123);
 SELECT days INTO current_days FROM cv.retention;
 keep:=coalesce(keep,current_days);
 IF keep NOT BETWEEN 1 AND 30 THEN RAISE EXCEPTION 'invalid retention'; END IF;
 SELECT coalesce(array_agg(day ORDER BY day),'{}') INTO expired FROM cv.days WHERE day<=today-keep;
 IF apply IS NOT TRUE THEN RETURN expired; END IF;
 IF keep<current_days AND confirm IS NOT TRUE THEN RAISE EXCEPTION 'confirmation required'; END IF;
 FOR i IN 0..2 LOOP
   d:=today+i;
   EXECUTE format('CREATE TABLE IF NOT EXISTS cv.%I PARTITION OF cv.spans FOR VALUES FROM (%L) TO (%L)','sp_'||to_char(d,'YYYYMMDD'),d,d+1);
   INSERT INTO cv.days VALUES(d) ON CONFLICT DO NOTHING;
 END LOOP;
 UPDATE cv.retention SET days=keep;
 FOREACH d IN ARRAY expired LOOP
   EXECUTE format('DROP TABLE cv.%I','sp_'||to_char(d,'YYYYMMDD'));
   DELETE FROM cv.claims WHERE day=d;
   DELETE FROM cv.stats WHERE day=d;
   DELETE FROM cv.days WHERE day=d;
 END LOOP;
 RETURN expired;
END $$;
SELECT cv.maintain(7,true,false);
CREATE FUNCTION cv.ready() RETURNS bool STABLE LANGUAGE SQL SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
 SELECT to_regclass('cv.sp_'||to_char(now() AT TIME ZONE 'UTC','YYYYMMDD')) IS NOT NULL
$$;
CREATE FUNCTION cv.label(ns text,v text,ok text[],deny text[]) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
 IF v IS NULL OR v !~ '^[A-Za-z0-9_.:/-]{1,128}$' THEN RAISE SQLSTATE '22023'; END IF;
 IF ns||'='||v=ANY(ok) AND NOT (ns||'='||v=ANY(deny)) THEN RETURN v; END IF;
 RETURN 'redacted';
END $$;
CREATE FUNCTION cv.require(valid boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF valid IS NOT TRUE THEN RAISE SQLSTATE '22023'; END IF; END $$;
-- A single parameterized invocation owns the entire atomic batch.
CREATE FUNCTION cv.ingest(raw text,allow_rules text,deny_rules text) RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
DECLARE
 now_at timestamptz=statement_timestamp(); today date=(now_at AT TIME ZONE 'UTC')::date;
 a text[]=string_to_array(allow_rules,E'\n'); b text[]=string_to_array(deny_rules,E'\n');
 doc jsonb; r jsonb; g jsonb; x jsonb; t jsonb; v cv.spans; n int=0; added int=0;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(9876123);
 PERFORM cv.require(octet_length(raw)<=1048576 AND raw IS JSON OBJECT WITH UNIQUE KEYS);
 doc:=raw::jsonb;
 PERFORM cv.require(doc-'resourceSpans'='{}' AND jsonb_array_length(doc->'resourceSpans') BETWEEN 1 AND 128);
 FOR r IN SELECT * FROM jsonb_array_elements(doc->'resourceSpans') LOOP
  t:=r#>'{resource,attributes,0,value,stringValue}';
  PERFORM cv.require(jsonb_typeof(t)='string' AND
    r-'scopeSpans'=jsonb_build_object('resource',jsonb_build_object('attributes',jsonb_build_array(
       jsonb_build_object('key','service.name','value',jsonb_build_object('stringValue',t)))))
    AND jsonb_array_length(r->'scopeSpans') BETWEEN 1 AND 128);
  v.service:=cv.label('service',t#>>'{}',a,b);
  FOR g IN SELECT * FROM jsonb_array_elements(r->'scopeSpans') LOOP
   PERFORM cv.require(g-'scope'-'spans'='{}' AND jsonb_array_length(g->'spans') BETWEEN 1 AND 128);
   t:=coalesce(g->'scope','{}');
   PERFORM cv.require(t-'name'-'version'='{}' AND jsonb_typeof(coalesce(t->'name','""'))='string'
     AND jsonb_typeof(coalesce(t->'version','""'))='string');
   v.scope:=CASE WHEN coalesce(t->>'name','')<>'' THEN cv.label('scope',t->>'name',a,b) END;
   v.version:=CASE WHEN coalesce(t->>'version','')<>'' THEN cv.label('version',t->>'version',a,b) END;
   FOR x IN SELECT * FROM jsonb_array_elements(g->'spans') LOOP
    n:=n+1;
    PERFORM cv.require(n<=128 AND x-ARRAY['traceId','spanId','parentSpanId','name','startTimeUnixNano','endTimeUnixNano','kind','status','flags']='{}'
      AND jsonb_typeof(x->'name')='string' AND jsonb_typeof(x->'traceId')='string' AND jsonb_typeof(x->'spanId')='string'
      AND (x->>'traceId')~'^[0-9a-f]{32}$' AND (x->>'traceId')!~'^0+$'
      AND (x->>'spanId')~'^[0-9a-f]{16}$' AND (x->>'spanId')!~'^0+$'
      AND (NOT x?'parentSpanId' OR (jsonb_typeof(x->'parentSpanId')='string'
        AND (x->>'parentSpanId')~'^[0-9a-f]{16}$' AND (x->>'parentSpanId')!~'^0+$'
        AND x->>'parentSpanId'<>x->>'spanId'))
      AND jsonb_typeof(x->'startTimeUnixNano')='string' AND jsonb_typeof(x->'endTimeUnixNano')='string'
      AND (x->>'startTimeUnixNano')~'^[1-9][0-9]{0,18}$' AND (x->>'endTimeUnixNano')~'^[1-9][0-9]{0,18}$'
      AND coalesce(x->'status','{}')-'code'='{}');
    FOREACH t IN ARRAY ARRAY[coalesce(x->'kind','0'),coalesce(x->'flags','0'),coalesce(x#>'{status,code}','0')] LOOP
      PERFORM cv.require(jsonb_typeof(t)='number' AND t::text~'^[0-9]+$');
    END LOOP;
    v.day:=today; v.received:=now_at;
    v.trace:=decode(x->>'traceId','hex'); v.span:=decode(x->>'spanId','hex');
    v.parent:=decode(x->>'parentSpanId','hex'); v.name:=cv.label('span',x->>'name',a,b);
    v.start_ns:=(x->>'startTimeUnixNano')::bigint; v.end_ns:=(x->>'endTimeUnixNano')::bigint;
    v.kind:=coalesce((x->>'kind')::int,0); v.status:=coalesce((x#>>'{status,code}')::int,0);
    v.flags:=coalesce((x->>'flags')::bigint,0);
    PERFORM cv.require(v.start_ns<=v.end_ns AND v.kind<=5 AND v.status<=2 AND v.flags<=4294967295);
    INSERT INTO cv.claims VALUES(v.trace,v.span,today) ON CONFLICT DO NOTHING;
    IF FOUND THEN INSERT INTO cv.spans SELECT v.*; added:=added+1; END IF;
   END LOOP;
  END LOOP;
 END LOOP;
 INSERT INTO cv.stats VALUES(today,n,n-added) ON CONFLICT(day) DO UPDATE
 SET received=stats.received+n,duplicates=stats.duplicates+n-added;
 RETURN added;
END $$;
GRANT USAGE ON SCHEMA cv TO cv_writer,cv_read,cv_ingest,cv_ops;
GRANT INSERT,SELECT ON cv.claims,cv.spans TO cv_writer;
GRANT SELECT,INSERT,UPDATE ON cv.stats TO cv_writer;
GRANT EXECUTE ON FUNCTION cv.require(boolean),cv.label(text,text,text[],text[]) TO cv_writer;
GRANT SELECT ON cv.visible TO cv_read;
GRANT EXECUTE ON FUNCTION cv.ready() TO cv_read,cv_ingest;
GRANT EXECUTE ON FUNCTION cv.maintain(int,boolean,boolean) TO cv_ops;
GRANT EXECUTE ON FUNCTION cv.ingest(text,text,text) TO cv_ingest;
RESET ROLE;
ALTER FUNCTION cv.ingest(text,text,text) OWNER TO cv_writer;
