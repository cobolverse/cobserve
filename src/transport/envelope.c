// SPDX-License-Identifier: MIT
// Length-delimited UTF-8 JSON. Decode strings in place, including ignored
// keys, so escaped aliases cannot smuggle a second value past the projection.
#include "envelope.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

struct slice {
  char *p;
  size_t n;
};
struct key {
  char *object;
  struct slice name;
};
enum scope { ENVELOPE, ITEM, EVENT, CONTEXTS, TRACE, LOGENTRY, IGNORE };
struct parser {
  char *p, *end;
  struct cv_event *out;
  size_t length;
  bool event_item, body_id, correlation;
  int error;
};
static bool eq(struct slice s, const char *value) {
  return s.n == strlen(value) && !memcmp(s.p, value, s.n);
}
static int cmp(const void *x, const void *y) {
  const struct key *a = x, *b = y;
  if (a->object != b->object)
    return a->object < b->object ? -1 : 1;
  if (a->name.n != b->name.n)
    return a->name.n < b->name.n ? -1 : 1;
  return memcmp(a->name.p, b->name.p, a->name.n);
}
static bool take(struct parser *s, char c) {
  if (s->p == s->end || *s->p != c)
    return false;
  s->p++;
  return true;
}
static void skip(struct parser *s) {
  while (s->p < s->end && memchr(" \n\t\r", *s->p, 4))
    s->p++;
}
static int hex4(struct parser *s) {
  int n = 0;
  for (int i = 0; i < 4; i++) {
    if (s->p == s->end)
      return -1;
    unsigned c = (unsigned char)*s->p++;
    n *= 16;
    if (c >= '0' && c <= '9')
      n += c - '0';
    else if ((c | 32) >= 'a' && (c | 32) <= 'f')
      n += (c | 32) - 'a' + 10;
    else
      return -1;
  }
  return n;
}
static bool string(struct parser *s, struct slice *value) {
  if (!take(s, '"'))
    return false;
  char *dest = value->p = s->p;
  while (s->p < s->end) {
    unsigned c = (unsigned char)*s->p++;
    if (c == '"') {
      value->n = dest - value->p;
      return true;
    }
    if (c < 32)
      return false;
    if (c == '\\') {
      if (s->p == s->end)
        return false;
      char esc = *s->p++;
      const char table[] = "\"\\/bfnrt";
      const char *q = memchr(table, esc, 8);
      if (q) {
        *dest++ = "\"\\/\b\f\n\r\t"[q - table];
        continue;
      }
      if (esc != 'u')
        return false;
      int u = hex4(s);
      if (u < 0 || (u >= 0xdc00 && u <= 0xdfff))
        return false;
      if (u >= 0xd800 && u <= 0xdbff) {
        if (!take(s, '\\') || !take(s, 'u'))
          return false;
        int v = hex4(s);
        if (v < 0xdc00 || v > 0xdfff)
          return false;
        u = 0x10000 + ((u - 0xd800) << 10) + v - 0xdc00;
      }
      c = u;
    } else if (c >= 128) {
      int n = c < 0xc2 || c > 0xf4 ? 0 : c < 0xe0 ? 1 : c < 0xf0 ? 2 : 3;
      if (!n || s->end - s->p < n)
        return false;
      c &= 0x7f >> (n + 1);
      for (int j = 0; j < n; j++) {
        unsigned b = (unsigned char)*s->p++;
        if ((b & 192) != 128)
          return false;
        c = (c << 6) | (b & 63);
      }
      if ((n == 2 && c < 2048) || (n == 3 && c < 65536) || c > 0x10ffff ||
          (c >= 0xd800 && c <= 0xdfff))
        return false;
    }
    if (c < 128)
      *dest++ = c;
    else {
      if (c >= 65536)
        *dest++ = 240 | (c >> 18);
      if (c >= 2048)
        *dest++ = (c >= 65536 ? 128 : 224) | ((c >> 12) & 63);
      *dest++ = (c >= 2048 ? 128 : 192) | ((c >> 6) & 63);
      *dest++ = 128 | (c & 63);
    }
  }
  return false;
}
static bool digits(struct parser *s) {
  char *p = s->p;
  while (s->p < s->end && *s->p >= '0' && *s->p <= '9')
    s->p++;
  return s->p != p;
}
static bool scalar(struct parser *s) {
  static const char *const literals[] = {"true", "false", "null"};
  for (size_t i = 0; i < 3; i++) {
    size_t n = strlen(literals[i]);
    if ((size_t)(s->end - s->p) >= n && !memcmp(s->p, literals[i], n)) {
      s->p += n;
      return true;
    }
  }
  take(s, '-');
  if (!take(s, '0') && !digits(s))
    return false;
  if (take(s, '.') && !digits(s))
    return false;
  if (take(s, 'e') || take(s, 'E')) {
    if (!take(s, '+'))
      take(s, '-');
    if (!digits(s))
      return false;
  }
  return true;
}
static bool id(struct slice v, size_t n) {
  if (v.n != n)
    return false;
  bool nonzero = false;
  for (size_t i = 0; i < n; i++) {
    if (!memchr("0123456789abcdef", v.p[i], 16))
      return false;
    if (v.p[i] != '0')
      nonzero = true;
  }
  return nonzero;
}
// A missing string has length zero. Space suffixes are significant on the
// wire but would otherwise compare equal in fixed-width COBOL fields.
static bool project(struct parser *s, enum scope scope, struct slice k,
                    struct slice v, char *start, enum scope *child) {
  struct cv_event *out = s->out;
  if (scope == ENVELOPE) {
    if (eq(k, "dsn")) {
      s->error = 401;
      return false;
    }
    if (eq(k, "event_id")) {
      if (!id(v, 32))
        return false;
      memcpy(out->id, v.p, 32);
    }
  } else if (scope == ITEM) {
    if (eq(k, "type"))
      s->event_item = eq(v, "event");
    if (eq(k, "length")) {
      if (*start < '1' || *start > '9' || s->p - start > 6)
        return false;
      for (; start < s->p; start++) {
        if (*start < '0' || *start > '9')
          return false;
        s->length = s->length * 10 + (*start - '0');
      }
    }
  } else if (scope == EVENT) {
    if (eq(k, "event_id"))
      s->body_id = id(v, 32) && !memcmp(out->id, v.p, 32);
    if (eq(k, "type") && !eq(v, "default") && !eq(v, "error"))
      return false;
    if (eq(k, "level")) {
      if (!v.n || v.n > 7 || v.p[v.n - 1] == ' ')
        return false;
      memset(out->level, ' ', 7);
      memcpy(out->level, v.p, v.n);
    }
    if (eq(k, "contexts") && *start == '{')
      *child = CONTEXTS;
    if (eq(k, "logentry") && *start == '{')
      *child = LOGENTRY;
  } else if (scope == CONTEXTS && eq(k, "trace")) {
    if (*start != '{')
      return false;
    *child = TRACE;
    s->correlation = true;
  } else if (scope == TRACE) {
    if (eq(k, "trace_id")) {
      if (!id(v, 32))
        return false;
      memcpy(out->trace, v.p, 32);
    }
    if (eq(k, "span_id")) {
      if (!id(v, 16))
        return false;
      memcpy(out->span, v.p, 16);
    }
  } else if (scope == LOGENTRY && eq(k, "formatted") && v.n && v.n <= 64 &&
             v.p[v.n - 1] != ' ') {
    memcpy(out->label, v.p, v.n);
  }
  return true;
}
struct frame {
  char *start;
  enum scope scope;
  bool first;
};
static bool scan(struct parser *s, enum scope root, struct key *keys,
                 size_t cap) {
  skip(s);
  struct frame stack[32] = {{s->p, root, true}};
  if (!take(s, '{'))
    return false;
  unsigned depth = 1;
  size_t nkeys = 0;
  while (depth) {
    struct frame *f = &stack[depth - 1];
    bool object = *f->start == '{';
    skip(s);
    if (take(s, object ? '}' : ']')) {
      depth--;
      continue;
    }
    if (!f->first && !take(s, ','))
      return false;
    f->first = false;
    skip(s);
    struct slice key = {0}, value = {0};
    if (object) {
      if (nkeys >= cap || !string(s, &key))
        return false;
      keys[nkeys++] = (struct key){f->start, key};
      skip(s);
      if (!take(s, ':'))
        return false;
      skip(s);
    }
    if (s->p == s->end)
      return false;
    char *start = s->p;
    bool nested = *start == '{' || *start == '[';
    if (*start == '"') {
      if (!string(s, &value))
        return false;
    } else if (!nested && !scalar(s))
      return false;
    enum scope child = IGNORE;
    if (object && !project(s, f->scope, key, value, start, &child))
      return false;
    if (nested) {
      if (depth == 32) {
        s->error = 413;
        return false;
      }
      stack[depth++] = (struct frame){s->p++, child, true};
    }
  }
  skip(s);
  if (s->p != s->end)
    return false;
  qsort(keys, nkeys, sizeof(*keys), cmp);
  for (size_t i = 1; i < nkeys; i++)
    if (!cmp(keys + i - 1, keys + i))
      return false;
  return true;
}
static bool json(struct parser *s, char *p, size_t n, enum scope scope) {
  // At minimum each key uses two quotes, a colon and a value.
  size_t cap = n / 4 + 1;
  struct key *keys = malloc(cap * sizeof(*keys));
  if (!keys) {
    s->error = 503;
    return false;
  }
  s->p = p;
  s->end = p + n;
  bool ok = scan(s, scope, keys, cap);
  free(keys);
  return ok;
}
int cv_parse(char *data, size_t size, struct cv_event *event) {
  if (size > EVENT_MAX)
    return 413;
  memset(event, ' ', sizeof(*event));
  memcpy(event->level, "error", 5);
  struct parser s = {.out = event, .error = 400};
  for (int i = 0; i < 2; i++) {
    char *lf = memchr(data, '\n', size);
    size_t n = lf ? (size_t)(lf - data) : size;
    if (n > 8192)
      return 413;
    if (!lf || !json(&s, data, n, i == 0 ? ENVELOPE : ITEM))
      return s.error;
    data = lf + 1;
    size -= n + 1;
  }
  if (!s.event_item || event->id[0] == ' ')
    return 400;
  if (!s.length) {
    char *lf = memchr(data, '\n', size);
    s.length = lf ? (size_t)(lf - data) : size;
  }
  if (size != s.length && !(size == s.length + 1 && data[s.length] == '\n'))
    return 400;
  if (!json(&s, data, s.length, EVENT))
    return s.error;
  if (!s.body_id ||
      (s.correlation && (event->trace[0] == ' ' || event->span[0] == ' ')))
    return 400;
  return 200;
}
