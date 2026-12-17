#include "libretro_min.h"
#include <stdarg.h>
#include <stdio.h>

static void arcadeglow_log(enum retro_log_level level, const char *fmt, ...) {
#ifndef DEBUG
    if (level < RETRO_LOG_WARN) return;
#endif
    static const char *tags[] = { "debug", "info", "warn", "error" };
    const char *tag = (level >= 0 && level <= RETRO_LOG_ERROR) ? tags[level] : "log";
    fprintf(stderr, "[core:%s] ", tag);
    va_list args;
    va_start(args, fmt);
    vfprintf(stderr, fmt, args);
    va_end(args);
}

retro_log_printf_t arcadeglow_log_function(void) {
    return arcadeglow_log;
}
