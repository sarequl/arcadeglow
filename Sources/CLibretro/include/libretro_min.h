// A minimal subset of the libretro API (https://www.libretro.com), enough for
// a software-rendered frontend. The full header lives in libretro-common and is
// MIT licensed. We only declare what Afterglow actually talks to.
#ifndef AFTERGLOW_LIBRETRO_MIN_H
#define AFTERGLOW_LIBRETRO_MIN_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <limits.h>

#define RETRO_API_VERSION 1

#define RETRO_DEVICE_NONE   0
#define RETRO_DEVICE_JOYPAD 1
#define RETRO_DEVICE_ANALOG 5

#define RETRO_DEVICE_ID_JOYPAD_MASK 256

#define RETRO_MEMORY_SAVE_RAM 0
#define RETRO_MEMORY_RTC      1

#define RETRO_ENVIRONMENT_EXPERIMENTAL 0x10000

enum retro_pixel_format {
    RETRO_PIXEL_FORMAT_0RGB1555 = 0,
    RETRO_PIXEL_FORMAT_XRGB8888 = 1,
    RETRO_PIXEL_FORMAT_RGB565   = 2,
    RETRO_PIXEL_FORMAT_UNKNOWN  = INT_MAX
};

enum retro_log_level {
    RETRO_LOG_DEBUG = 0,
    RETRO_LOG_INFO,
    RETRO_LOG_WARN,
    RETRO_LOG_ERROR,
    RETRO_LOG_DUMMY = INT_MAX
};

typedef void (*retro_log_printf_t)(enum retro_log_level level, const char *fmt, ...);

struct retro_log_callback { retro_log_printf_t log; };

struct retro_message { const char *msg; unsigned frames; };

struct retro_variable { const char *key; const char *value; };

struct retro_game_info {
    const char *path;
    const void *data;
    size_t      size;
    const char *meta;
};

struct retro_system_info {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool        need_fullpath;
    bool        block_extract;
};

struct retro_game_geometry {
    unsigned base_width;
    unsigned base_height;
    unsigned max_width;
    unsigned max_height;
    float    aspect_ratio;
};

struct retro_system_timing {
    double fps;
    double sample_rate;
};

struct retro_system_av_info {
    struct retro_game_geometry geometry;
    struct retro_system_timing timing;
};

typedef void (*retro_frame_time_callback_t)(int64_t usec);
struct retro_frame_time_callback {
    retro_frame_time_callback_t callback;
    int64_t reference;
};

typedef bool    (*retro_environment_t)(unsigned cmd, void *data);
typedef void    (*retro_video_refresh_t)(const void *data, unsigned width, unsigned height, size_t pitch);
typedef void    (*retro_audio_sample_t)(int16_t left, int16_t right);
typedef size_t  (*retro_audio_sample_batch_t)(const int16_t *data, size_t frames);
typedef void    (*retro_input_poll_t)(void);
typedef int16_t (*retro_input_state_t)(unsigned port, unsigned device, unsigned index, unsigned id);

/// Variadic log sink implemented in C (Swift cannot define C variadic functions).
retro_log_printf_t afterglow_log_function(void);

#endif
