-- SPDX-License-Identifier: MIT
-- Keep v1 immutable. The worker can call the two write functions only.
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='cv_sentry') THEN
    CREATE ROLE cv_sentry LOGIN;
  END IF;
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='cv_sentry' AND
             (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls OR NOT rolcanlogin))
     OR EXISTS (SELECT FROM pg_auth_members WHERE member='cv_sentry'::regrole)
  THEN RAISE EXCEPTION 'unexpected cv_sentry privileges'; END IF;
END $$;
SET LOCAL ROLE cv_owner;
CREATE TABLE cv.project(
  singleton boolean PRIMARY KEY CHECK(singleton),
  project text NOT NULL CHECK(project ~ '^[1-9][0-9]{0,9}$')
);
CREATE TABLE cv.events(
  event_id bytea PRIMARY KEY CHECK(octet_length(event_id)=16 AND event_id<>decode(repeat('00',16),'hex')),
  received timestamptz NOT NULL,
  level text NOT NULL CHECK(level IN ('debug','info','warning','error','fatal')),
  label text NOT NULL CHECK(label IN ('COBOL_ERROR','JOB_FAILED','IO_ERROR','JOB_WARNING','redacted')),
  trace bytea CHECK(octet_length(trace)=16 AND trace<>decode(repeat('00',16),'hex')),
  span bytea CHECK(octet_length(span)=8 AND span<>decode(repeat('00',8),'hex')),
  CHECK((trace IS NULL)=(span IS NULL))
);
CREATE INDEX ON cv.events(received DESC,event_id DESC);
CREATE INDEX ON cv.events(level,received DESC,event_id DESC);
CREATE VIEW cv.visible_events WITH (security_barrier=true) AS
 SELECT event_id,received,level,
    json_build_object('eventId',encode(event_id,'hex'),
      'receivedUs',(extract(epoch FROM received)*1000000)::bigint::text,
      'level',level,'label',label,'traceId',encode(trace,'hex'),'spanId',encode(span,'hex')) AS item,
    (extract(epoch FROM received)*1000000)::bigint AS us
 FROM cv.events WHERE received>=
  ((now() AT TIME ZONE 'UTC')::date-(SELECT days-1 FROM cv.retention))::timestamp AT TIME ZONE 'UTC';

CREATE FUNCTION cv.bind_project(p text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
BEGIN
 INSERT INTO cv.project VALUES(true,p) ON CONFLICT DO NOTHING;
 RETURN EXISTS(SELECT FROM cv.project WHERE project=p);
END $$;

CREATE FUNCTION cv.record_event(p text,id text,lvl text,tag text,t text,s text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
BEGIN
 PERFORM pg_advisory_xact_lock_shared(9876123);
 IF NOT EXISTS(SELECT FROM cv.project WHERE project=p) THEN
   RAISE EXCEPTION 'unbound project';
 END IF;
 INSERT INTO cv.events VALUES(decode(id,'hex'),statement_timestamp(),lvl,tag,
                              decode(t,'hex'),decode(s,'hex'))
 ON CONFLICT DO NOTHING;
END $$;

-- Preserve the original partition planner. Serialize both retention paths.
ALTER FUNCTION cv.maintain(int,boolean,boolean) RENAME TO maintain_traces;
REVOKE EXECUTE ON FUNCTION cv.maintain_traces(int,boolean,boolean) FROM cv_ops;
CREATE FUNCTION cv.maintain(keep int,apply boolean,confirm boolean) RETURNS date[]
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
DECLARE cutoff date; expired date[];
BEGIN
 PERFORM pg_advisory_xact_lock(9876123);
 SELECT (now() AT TIME ZONE 'UTC')::date-coalesce(keep,days)+1 INTO cutoff FROM cv.retention;
 expired:=cv.maintain_traces(keep,apply,confirm);
 SELECT ARRAY(SELECT unnest(expired) UNION
              SELECT (received AT TIME ZONE 'UTC')::date FROM cv.events
              WHERE received<cutoff::timestamp AT TIME ZONE 'UTC' ORDER BY 1) INTO expired;
 IF apply IS TRUE THEN
   DELETE FROM cv.events WHERE received<cutoff::timestamp AT TIME ZONE 'UTC';
 END IF;
 RETURN expired;
END $$;
CREATE FUNCTION cv.sentry_ready() RETURNS boolean STABLE
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,cv,pg_temp AS $$
 SELECT to_regclass('cv.events') IS NOT NULL AND EXISTS(SELECT FROM cv.project)
   AND has_function_privilege('cv_sentry', 'cv.record_event(text,text,text,text,text,text)', 'EXECUTE')
   AND has_function_privilege('cv_sentry', 'cv.bind_project(text)', 'EXECUTE')
$$;
GRANT USAGE ON SCHEMA cv TO cv_sentry;
GRANT EXECUTE ON FUNCTION cv.sentry_ready() TO cv_sentry;
GRANT SELECT ON cv.visible_events TO cv_read;
GRANT EXECUTE ON FUNCTION cv.bind_project(text),cv.record_event(text,text,text,text,text,text) TO cv_sentry;
GRANT EXECUTE ON FUNCTION cv.maintain(int,boolean,boolean) TO cv_ops;
RESET ROLE;
