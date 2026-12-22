/*
 * Recovery message callbacks used by the macOS TestDisk bridge.
 * The SwiftUI app confirms writes before calling the engine.
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <stdarg.h>
#include <stdio.h>
#include "types.h"
#include "common.h"
#include "log.h"
#include "recovery_messages.h"

int need_to_stop = 0;

int ask_confirmation(const char *_format, ...)
{
  va_list ap;
  char message[512];
  va_start(ap, _format);
  vsnprintf(message, sizeof(message), _format, ap);
  va_end(ap);
  log_info("%s yes\n", message);
  return 1;
}

void display_message(const char *msg)
{
  if (msg != NULL)
    log_info("%s", msg);
}
