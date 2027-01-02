// SPDX-License-Identifier: MIT
// Single-threaded HTTP framing and parameter binding for CVROUTE.
#include "envelope.h"
#include <arpa/inet.h>
#include <fcntl.h>
#if __has_include(<libpq-fe.h>)
#include <libpq-fe.h>
#else
#include <postgresql/libpq-fe.h>
#endif
#include <microhttpd.h>
#include <openssl/crypto.h>
#include <regex.h>
#include <signal.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#define MAX_BODY 1048576
#define RULES 141312
struct request {
  char mode, method, path[2048], auth, origin, media, query, now[15], low[10],
      high[10], limit[3], id[32], code[3], action, reply[262144];
  char args[6][130], *body;
  size_t size, headers;
  unsigned auths, origins, types, encodings, lengths, transfers;
  long long started;
  int error;
  bool admitted, events, bad_event_target;
  size_t declared;
};
static char secret[66], allow[RULES + 1], deny[RULES + 1], html[131072];
static const char *origin, *db;
static bool ingest, sentry, wrong_project;
static const char *project;
static char endpoint[32];
static volatile sig_atomic_t done;
static PGconn *conn;
static PGresult *result;
static int row, delay = 1;
static long long retry;
static struct request *active;
extern int CVROUTE(struct request *), CVPOST(struct request *);
extern char **environ;
static void finish(int sig) {
  (void)sig;
  done = 1;
}
static long long millis(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}
static bool matches(const char *s, const char *expr) {
  regex_t re;
  if (regcomp(&re, expr, REG_EXTENDED | REG_NOSUB))
    return false;
  bool ok = !regexec(&re, s, 0, NULL, 0);
  regfree(&re);
  return ok;
}
static bool load(const char *path, char *buf, size_t cap, bool key) {
  if (!path || *path != '/')
    return false;
  int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0)
    return false;
  struct stat st;
  bool ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size >= 0 &&
            (size_t)st.st_size < cap &&
            (!key || (st.st_uid == geteuid() && !(st.st_mode & 077))) &&
            read(fd, buf, cap) == st.st_size && !memchr(buf, 0, st.st_size);
  close(fd);
  return ok;
}
static bool policy(const char *path, char *buf) {
  if (!path)
    return true;
  if (!load(path, buf, RULES + 1, false))
    return false;
  unsigned n = 0;
  for (char *p = buf; *p;) {
    char *e = strchr(p, '\n');
    if (!e || ++n > 1024)
      return false;
    *e = 0;
    if (!matches(p, "^(service|scope|span|version)=[a-zA-Z0-9_.:/-]{1,128}$"))
      return false;
    for (char *q = buf; q < p; q = strchr(q, '\n') + 1)
      if (!strncmp(q, p, e - p) && q[e - p] == '\n')
        return false;
    *e = '\n';
    p = e + 1;
  }
  return true;
}
static void clear_result(void) {
  PQclear(result);
  result = NULL;
  row = 0;
}
static void lost(void) {
  clear_result();
  PQfinish(conn);
  conn = NULL;
  retry = millis() + 1000 * delay;
  delay = delay < 16 ? delay * 2 : 30;
}
static bool connect_db(void) {
  if (conn && PQstatus(conn) == CONNECTION_OK)
    return true;
  if (conn) {
    lost();
    return false;
  }
  if (millis() < retry)
    return false;
  const char *keys[] = {"dbname",          "host",    "user",
                        "connect_timeout", "options", NULL};
  const char *vals[] = {db,
                        getenv("PGHOST"),
                        sentry   ? "cv_sentry"
                        : ingest ? "cv_ingest"
                                 : "cv_read",
                        "2",
                        "-c statement_timeout=2000 -c search_path=pg_catalog "
                        "-c client_encoding=UTF8",
                        NULL};
  conn = PQconnectdbParams(keys, vals, 0);
  if (!conn || PQstatus(conn) != CONNECTION_OK) {
    lost();
    return false;
  }
  if (sentry) {
    PGresult *bind = PQexecParams(conn, "SELECT cv.bind_project($1)", 1, NULL,
                                  &project, NULL, NULL, 0);
    bool ok =
        bind && PQresultStatus(bind) == PGRES_TUPLES_OK && PQntuples(bind) == 1;
    wrong_project = ok && strcmp(PQgetvalue(bind, 0, 0), "t");
    PQclear(bind);
    if (!ok || wrong_project) {
      lost();
      return false;
    }
  }
  delay = 1;
  return true;
}
static void field(char *out, size_t n, const char *s) {
  size_t k = strlen(s);
  memset(out, ' ', n);
  memcpy(out, s, k > n ? n : k);
}
int CVSCAN(struct cv_event *event, char *code) {
  int status = cv_parse(active->body, active->size, event);
  char text[4];
  snprintf(text, sizeof(text), "%03u", (unsigned)status % 1000);
  memcpy(code, text, 3);
  return 0;
}
static void unpad(char *dest, const char *src, size_t n) {
  while (n && src[n - 1] == ' ')
    n--;
  memcpy(dest, src, n);
  dest[n] = 0;
}
int CVEXEC(char *sql, char *code, const struct cv_event *event) {
  struct request *r = active;
  clear_result();
  if (!connect_db()) {
    memcpy(code, "503", 3);
    return 0;
  }
  char query[2049] = {0}, id[33] = {0};
  memcpy(query, sql, 2048);
  memcpy(id, r->id, 32);
  const char *v[6] = {0};
  int count = 0;
  char (*a)[130] = r->args;
  const char *limit = *a[2] ? a[2] : "50";
  char level[8], label[65], trace[33], span[17];
  if (r->action == 'I' && sentry) {
    unpad(id, event->id, 32);
    unpad(level, event->level, 7);
    unpad(label, event->label, 64);
    unpad(trace, event->trace, 32);
    unpad(span, event->span, 16);
    v[0] = project;
    v[1] = id;
    v[2] = level;
    v[3] = label;
    v[4] = *trace ? trace : NULL;
    v[5] = *span ? span : NULL;
    count = 6;
  } else if (r->action == 'I') {
    v[0] = r->body;
    v[1] = allow;
    v[2] = deny;
    count = 3;
  }
  if (r->action == 'S' || r->action == 'A') {
    v[0] = a[0];
    v[1] = a[1];
    v[2] = *a[3] ? a[3] : NULL;
    v[3] = *a[4] ? a[4] : NULL;
    v[4] = limit;
    count = 5;
  }
  if (r->action == 'T' || r->action == 'E' || r->action == 'D') {
    v[0] = id;
    count = 1;
    if (r->action == 'T') {
      if (*a[5]) {
        char *p = strchr(a[5], '.');
        *p = 0;
        v[1] = a[5];
        v[2] = p + 1;
      }
      v[3] = limit;
      count = 4;
    }
  }
  result = PQexecParams(conn, query, count, NULL, v, NULL, NULL, 0);
  if (!result || PQresultStatus(result) != PGRES_TUPLES_OK) {
    const char *err =
        result ? PQresultErrorField(result, PG_DIAG_SQLSTATE) : NULL;
    if (err && (!strncmp(err, "22", 2) || !strcmp(err, "23514")))
      memcpy(code, "400", 3);
    else {
      memcpy(code, "503", 3);
      lost();
    }
  } else if (!PQntuples(result)) {
    if (r->action == 'R')
      memcpy(code, "503", 3);
    if (r->action == 'E' || r->action == 'D')
      memcpy(code, "404", 3);
  }
  return 0;
}
int CVMORE(char *unused) {
  (void)unused;
  return !result || row >= PQntuples(result);
}
int CVNEXT(char *rec) {
  if (CVMORE(rec))
    return 1;
  const size_t widths[] = {2048, 50, 19, 19};
  for (int i = 0; i < 4; i++) {
    field(rec, widths[i],
          i < PQnfields(result) ? PQgetvalue(result, row, i) : "");
    rec += widths[i];
  }
  row++;
  return 0;
}
static enum MHD_Result argument(void *cls, enum MHD_ValueKind kind,
                                const char *k, const char *v) {
  (void)kind;
  struct request *r = cls;
  const char *names[] = {"from", "to", "limit", "service", "before", "after"};
  const char *patterns[] = {
      "^[1-9][0-9]{0,9}$", "^[1-9][0-9]{0,9}$",
      "^[1-9][0-9]{0,2}$", "^[a-zA-Z0-9_.:/-]{1,128}$",
      "^[0-9a-f]{32}$",    "^[1-9][0-9]{0,18}[.][0-9a-f]{16}$"};
  if (r->events) {
    names[3] = "level";
    patterns[3] = "^(debug|info|warning|error|fatal)$";
    patterns[4] = "^[1-9][0-9]{0,15}[.][a-f0-9]{32}$";
  }
  int i = 0;
  while (i < 6 && strcmp(k, names[i]))
    i++;
  if (i == 6 || !v || r->args[i][0] || !matches(v, patterns[i]) ||
      (i == 4 && !r->events && strspn(v, "0") == 32) ||
      (r->events &&
       (i == 5 || (i == 4 && (strtoull(v, NULL, 10) > 9223372036999999ULL ||
                              strspn(strchr(v, '.') + 1, "0") == 32)))) ||
      (i == 5 && (strspn(strchr(v, '.') + 1, "0") == 16 ||
                  strtoull(v, NULL, 10) > 9223372036854775807ULL))) {
    r->query = '!';
    return MHD_NO;
  }
  strcpy(r->args[i], v);
  char type = i == 5 ? 'T' : i == 2 ? 'B' : 'S';
  if (r->query == ' ' || r->query == 'B')
    r->query = type;
  else if (type != 'B' && type != r->query) {
    r->query = '!';
    return MHD_NO;
  }
  return MHD_YES;
}
static bool sentry_auth(const char *v) {
  if (strncmp(v, "Sentry ", 7))
    return false;
  v += 7;
  unsigned seen = 0;
  for (;;) {
    while (*v == ' ')
      v++;
    const char *end = strchr(v, ',');
    const char *last = end ? end : v + strlen(v);
    while (last > v && last[-1] == ' ')
      last--;
    const char *eq = memchr(v, '=', last - v);
    if (!eq || eq + 1 == last)
      return false;
    size_t len = last - eq - 1;
    unsigned mask = 0;
    if (eq - v == 10 && !memcmp(v, "sentry_key", 10)) {
      if (len != 32 || CRYPTO_memcmp(eq + 1, secret, 32))
        return false;
      mask = 1;
    } else if (eq - v == 14 && !memcmp(v, "sentry_version", 14)) {
      if (len != 1 || eq[1] != '7')
        return false;
      mask = 2;
    } else if (eq - v == 13 && !memcmp(v, "sentry_client", 13)) {
      if (len > 128)
        return false;
      for (const char *p = eq + 1; p < last; p++)
        if (*p < 32 || *p > 126)
          return false;
      mask = 4;
    } else if (eq - v == 16 && !memcmp(v, "sentry_timestamp", 16)) {
      if (len > 20 || strspn(eq + 1, "0123456789") != len)
        return false;
      mask = 8;
    } else
      return false;
    if (mask & seen)
      return false;
    seen |= mask;
    if (!end)
      return (seen & 3) == 3;
    v = end + 1;
  }
}
static enum MHD_Result header(void *cls, enum MHD_ValueKind kind, const char *k,
                              const char *v) {
  (void)kind;
  struct request *r = cls;
  if (!v)
    v = "";
  r->headers += strlen(k) + strlen(v) + 4;
  if (sentry && !strcasecmp(k, "X-Sentry-Auth")) {
    r->auth = ++r->auths == 1 && sentry_auth(v) ? 'Y' : 'N';
  } else if (!strcasecmp(k, "Authorization") ||
             (sentry && (!strcasecmp(k, "Cookie") ||
                         !strcasecmp(k, "Proxy-Authorization")))) {
    if (++r->auths == 1 && !sentry && strlen(v) == 71 &&
        !memcmp(v, "Bearer ", 7) && !CRYPTO_memcmp(v + 7, secret, 64))
      r->auth = 'Y';
    else
      r->auth = 'N';
  } else if (!strcasecmp(k, "Origin")) {
    if (++r->origins != 1 || ingest || sentry || strcmp(v, origin))
      r->origin = 'N';
  } else if (!strcasecmp(k, "Content-Type")) {
    if (++r->types != 1 ||
        (sentry ? strcasecmp(v, "application/x-sentry-envelope")
                : (strcasecmp(v, "application/json") &&
                   strcasecmp(v, "application/json; charset=utf-8") &&
                   strcasecmp(v, "application/json;charset=utf-8"))))
      r->media = 'N';
  } else if (!strcasecmp(k, "Content-Encoding")) {
    if (++r->encodings != 1 || strcasecmp(v, "identity"))
      r->media = 'N';
  } else if (!strcasecmp(k, "Content-Length")) {
    r->lengths++;
    if (sentry) {
      if (!*v || strspn(v, "0123456789") != strlen(v))
        r->error = 400;
      r->declared = strtoull(v, NULL, 10);
    }
  } else if (!strcasecmp(k, "Transfer-Encoding")) {
    r->transfers++;
    if (strcasecmp(v, "chunked"))
      r->error = 400;
  }
  return MHD_YES;
}
static void *begin(void *cls, const char *uri, struct MHD_Connection *con) {
  (void)cls;
  (void)con;
  struct request *r = calloc(1, sizeof(*r));
  if (!r)
    return NULL;
  memset(r, ' ', offsetof(struct request, args));
  r->started = millis();
  if (strlen(uri) > 2048)
    r->error = 414;
  else if (strstr(uri, "%00") || strchr(uri, ' '))
    r->error = 400;
  else if (sentry) {
    if (strchr(uri, '?'))
      r->error = 400;
    else if (!strcmp(uri, endpoint))
      r->path[0] = 'X';
    else if (strcmp(uri, "/live") && strcmp(uri, "/ready"))
      r->error = 404;
  } else if (!ingest) {
    const char *query = strchr(uri, '?');
    r->bad_event_target =
        memchr(uri, '%', strcspn(uri, "?")) ||
        (query && (!query[1] || query[1] == '&' || strstr(query, "&&") ||
                   query[strlen(query) - 1] == '&'));
  }
  return r;
}
static void end(void *cls, struct MHD_Connection *con, void **ptr,
                enum MHD_RequestTerminationCode why) {
  (void)cls;
  (void)con;
  (void)why;
  struct request *r = *ptr;
  if (r) {
    if (sentry && r->body)
      OPENSSL_cleanse(r->body, r->size);
    free(r->body);
    free(r);
    *ptr = NULL;
  }
}
static enum MHD_Result respond(struct request *r, struct MHD_Connection *con,
                               int code) {
  char error[128];
  const char *data = r->reply;
  size_t len = sizeof(r->reply);
  if (r->action == 'L' || r->action == 'R' || (sentry && code >= 400))
    len = 0;
  else if (code >= 400) {
    int rpc = code == 401                  ? 16
              : code == 403                ? 7
              : code == 404                ? 5
              : code == 405 || code == 415 ? 12
              : code == 408                ? 4
              : code == 503                ? 14
              : code == 400                ? 3
                                           : 8;
    if (ingest)
      snprintf(error, sizeof(error),
               "{\"code\":%d,\"message\":\"request rejected\"}", rpc);
    else
      snprintf(error, sizeof(error), "{\"error\":\"http_%d\"}", code);
    data = error;
    len = strlen(data);
  } else if (r->action == 'H') {
    data = html;
    len = strlen(html);
  } else
    while (len && data[len - 1] == ' ')
      len--;
  struct MHD_Response *res =
      MHD_create_response_from_buffer(len, (void *)data, MHD_RESPMEM_MUST_COPY);
  if (!res)
    return MHD_NO;
  MHD_add_response_header(res, "Content-Type",
                          code == 200 && r->action == 'H'
                              ? "text/html; charset=utf-8"
                              : "application/json");
  MHD_add_response_header(res, "Cache-Control", "no-store");
  MHD_add_response_header(res, "X-Content-Type-Options", "nosniff");
  MHD_add_response_header(
      res, "Content-Security-Policy",
      "default-src 'none'; script-src 'unsafe-inline'; style-src "
      "'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri "
      "'none'; form-action 'none'");
  MHD_add_response_header(res, "Connection", "close");
  if (code == 401)
    MHD_add_response_header(res, "WWW-Authenticate",
                            sentry ? "Sentry" : "Bearer");
  if (code == 405)
    MHD_add_response_header(res, "Allow", r->action == 'I' ? "POST" : "GET");
  if (code == 429 || code == 503)
    MHD_add_response_header(res, "Retry-After", "1");
  enum MHD_Result rc = MHD_queue_response(con, code, res);
  MHD_destroy_response(res);
  fprintf(stderr, "route=%c status=%dxx elapsed_ms=%lld rows=%d\n", r->action,
          code / 100, millis() - r->started, row);
  clear_result();
  return rc;
}
static bool bounded(const char *body) {
  int depth = 0;
  bool quote = false;
  for (const char *p = body; *p; p++) {
    if (quote && *p == '\\' && p[1])
      p++;
    else if (*p == '"')
      quote = !quote;
    else if (!quote && (*p == '{' || *p == '[')) {
      if (++depth > 16)
        return false;
    } else if (!quote && (*p == '}' || *p == ']'))
      depth--;
  }
  return true;
}
static int status(struct request *r) {
  return (r->code[0] - 48) * 100 + (r->code[1] - 48) * 10 + r->code[2] - 48;
}
static enum MHD_Result handle(void *cls, struct MHD_Connection *con,
                              const char *url, const char *method,
                              const char *version, const char *chunk,
                              size_t *size, void **ptr) {
  (void)cls;
  (void)version;
  struct request *r = *ptr;
  if (!r)
    return MHD_NO;
  active = r;
  if (millis() - r->started >= ((ingest || sentry) ? 4000 : 10000))
    r->error = 408;
  if (!r->admitted) {
    r->mode = sentry ? 'X' : ingest ? 'I' : 'Q';
    r->method = !strcmp(method, "GET")    ? 'G'
                : !strcmp(method, "POST") ? 'P'
                                          : '?';
    r->origin = r->media = 'Y';
    field(r->path, sizeof(r->path),
          sentry && r->path[0] == 'X' ? "/envelope" : url);
    MHD_get_connection_values(con, MHD_HEADER_KIND, header, r);
    if (!r->types)
      r->media = 'N';
    if (r->lengths > 1 || r->transfers > 1 || (r->transfers && r->lengths))
      r->error = 400;
    if (r->headers > 8192)
      r->error = 431;
    if (r->error)
      return respond(r, con, r->error);
    r->events = !ingest && !sentry && !strncmp(url, "/api/v1/events", 14);
    if (r->events && r->bad_event_target)
      r->query = '!';
    if (r->query != '!')
      MHD_get_connection_values(con, MHD_GET_ARGUMENT_KIND, argument, r);
    char tmp[64];
    snprintf(tmp, sizeof(tmp), "%015lld%010lu%010lu%03lu", millis(),
             strtoul(r->args[0], NULL, 10), strtoul(r->args[1], NULL, 10),
             *r->args[2] ? strtoul(r->args[2], NULL, 10) : 50UL);
    memcpy(r->now, tmp, 15);
    memcpy(r->low, tmp + 15, 10);
    memcpy(r->high, tmp + 25, 10);
    memcpy(r->limit, tmp + 35, 3);
    CVROUTE(r);
    if (status(r) != 100)
      return respond(r, con, status(r));
    if (sentry) {
      if (r->lengths != 1 || r->transfers)
        return respond(r, con, 400);
      if (r->declared > EVENT_MAX)
        return respond(r, con, 413);
    }
    r->body = malloc((sentry ? EVENT_MAX : MAX_BODY) + 1);
    if (!r->body)
      return respond(r, con, 503);
    r->admitted = true;
    return MHD_YES;
  }
  if (*size) {
    if (*size > (sentry ? EVENT_MAX : MAX_BODY) - r->size)
      r->error = 413;
    else if (!r->error) {
      memcpy(r->body + r->size, chunk, *size);
      r->size += *size;
    }
    *size = 0;
    return MHD_YES;
  }
  if (r->error)
    return respond(r, con, r->error);
  r->body[r->size] = 0;
  if (memchr(r->body, 0, r->size) ||
      (sentry ? r->size != r->declared : !bounded(r->body)))
    return respond(r, con, 400);
  CVPOST(r);
  return respond(r, con, status(r));
}
int CVSERVE(char *mode) {
  ingest = *mode == 'i';
  sentry = *mode == 's';
  origin = getenv("COBSERVE_ORIGIN");
  const char *target = getenv("COBSQL_DB"), *host = getenv("PGHOST");
  for (char **e = environ; *e; e++)
    if (!strncmp(*e, "COBSERVE_", 9) &&
        (sentry ? (strncmp(*e, "COBSERVE_SENTRY_KEY_FILE=", 25) &&
                   strncmp(*e, "COBSERVE_SENTRY_PROJECT=", 24))
                : (strncmp(*e, "COBSERVE_TOKEN_FILE=", 20) &&
                   strncmp(*e, "COBSERVE_ALLOW_FILE=", 20) &&
                   strncmp(*e, "COBSERVE_DENY_FILE=", 19) &&
                   strncmp(*e, "COBSERVE_ORIGIN=", 16))))
      return 2;
  if (!target ||
      strcmp(target, sentry   ? "dbname=cv user=cv_sentry"
                     : ingest ? "dbname=cv user=cv_ingest"
                              : "dbname=cv user=cv_read") ||
      !host || *host != '/' || strchr(host, ',') || getenv("PGHOSTADDR") ||
      getenv("PGSERVICE"))
    return 2;
  db = "cv";
  if (sentry) {
    project = getenv("COBSERVE_SENTRY_PROJECT");
    if (!project || !matches(project, "^[1-9][0-9]{0,9}$") ||
        !load(getenv("COBSERVE_SENTRY_KEY_FILE"), secret, 34, true))
      return 2;
    if (secret[32] == '\n')
      secret[32] = 0;
    if (!matches(secret, "^[0-9a-f]{32}$"))
      return 2;
    snprintf(endpoint, sizeof(endpoint), "/api/%s/envelope/", project);
    if (!connect_db() && wrong_project)
      return 2;
  } else {
    if (!load(getenv("COBSERVE_TOKEN_FILE"), secret, sizeof(secret), true))
      return 2;
    if (secret[64] == '\n')
      secret[64] = 0;
    if (!matches(secret, "^[0-9a-f]{64}$") ||
        !policy(getenv("COBSERVE_ALLOW_FILE"), allow) ||
        !policy(getenv("COBSERVE_DENY_FILE"), deny))
      return 2;
    if (!ingest) {
      if (!origin ||
          (strcmp(origin, "http://127.0.0.1:8080") &&
           !matches(origin, "^https://[a-zA-Z0-9.-]+(:[0-9]{1,5})?$")))
        return 2;
      char *path = realpath("web/index.html", NULL);
      bool ok = load(path, html, sizeof(html), false);
      free(path);
      if (!ok)
        return 2;
    }
  }
  struct sockaddr_in sa = {.sin_family = AF_INET,
                           .sin_port = htons(sentry   ? 4321
                                             : ingest ? 4320
                                                      : 8080),
                           .sin_addr = {.s_addr = htonl(INADDR_LOOPBACK)}};
  signal(SIGTERM, finish);
  signal(SIGINT, finish);
  signal(SIGPIPE, SIG_IGN);
  struct MHD_Daemon *server = MHD_start_daemon(
      MHD_USE_NO_THREAD_SAFETY, 0, NULL, NULL, handle, NULL,
      MHD_OPTION_SOCK_ADDR, &sa, MHD_OPTION_CONNECTION_LIMIT, 16u,
      MHD_OPTION_CONNECTION_MEMORY_LIMIT, (size_t)32768,
      MHD_OPTION_CONNECTION_TIMEOUT, (ingest || sentry) ? 4u : 10u,
      MHD_OPTION_STRICT_FOR_CLIENT, 1, MHD_OPTION_NOTIFY_COMPLETED, end, NULL,
      MHD_OPTION_URI_LOG_CALLBACK, begin, NULL, MHD_OPTION_END);
  if (!server)
    return 2;
  int rc = 0;
  while (!done) {
    if (MHD_run_wait(server, 100) != MHD_YES) {
      rc = 1;
      break;
    }
  }
  MHD_stop_daemon(server);
  clear_result();
  PQfinish(conn);
  return rc;
}
