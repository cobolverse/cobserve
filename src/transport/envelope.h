// SPDX-License-Identifier: MIT
#pragma once
#include <stddef.h>
#define EVENT_MAX 262144
// Fixed-width prefix of CVEVENT.cpy. No string terminators cross this ABI.
struct cv_event {
  char id[32], level[7], label[64], trace[32], span[16];
};
int cv_parse(char *data, size_t size, struct cv_event *event);
