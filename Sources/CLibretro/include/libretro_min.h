// A minimal subset of the libretro API (https://www.libretro.com), enough for
// a software-rendered frontend. The full header lives in libretro-common and is
// MIT licensed. We only declare what ArcadeGlow actually talks to.
#ifndef ARCADEGLOW_LIBRETRO_MIN_H
#define ARCADEGLOW_LIBRETRO_MIN_H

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
retro_log_printf_t arcadeglow_log_function(void);

// ---- Hardware rendering (OpenGL) ----

#define RETRO_HW_FRAME_BUFFER_VALID ((void*)-1)

enum retro_hw_context_type {
    RETRO_HW_CONTEXT_NONE             = 0,
    RETRO_HW_CONTEXT_OPENGL           = 1,
    RETRO_HW_CONTEXT_OPENGLES2        = 2,
    RETRO_HW_CONTEXT_OPENGL_CORE      = 3,
    RETRO_HW_CONTEXT_OPENGLES3        = 4,
    RETRO_HW_CONTEXT_OPENGLES_VERSION = 5,
    RETRO_HW_CONTEXT_VULKAN           = 6,
    RETRO_HW_CONTEXT_DUMMY = INT_MAX
};

typedef void (*retro_hw_context_reset_t)(void);
typedef uintptr_t (*retro_hw_get_current_framebuffer_t)(void);
typedef void (*retro_proc_address_t)(void);
typedef retro_proc_address_t (*retro_hw_get_proc_address_t)(const char *sym);

struct retro_hw_render_callback {
    enum retro_hw_context_type context_type;
    retro_hw_context_reset_t context_reset;
    retro_hw_get_current_framebuffer_t get_current_framebuffer;
    retro_hw_get_proc_address_t get_proc_address;
    bool depth;
    bool stencil;
    bool bottom_left_origin;
    unsigned version_major;
    unsigned version_minor;
    bool cache_context;
    retro_hw_context_reset_t context_destroy;
    bool debug_context;
};

/// Offscreen OpenGL host (gl_host.c). All calls must happen on the emulation thread.
/// `core_profile` asks for a 3.2+ core context (macOS gives 4.1); otherwise legacy 2.1.
bool arcadeglow_gl_create(bool core_profile, bool depth, bool stencil, unsigned width, unsigned height);
void arcadeglow_gl_make_current(void);
/// Reads the top-left `width` x `height` of the FBO as BGRA, top row first.
bool arcadeglow_gl_read(void *dst, unsigned width, unsigned height, bool bottom_left_origin);
void arcadeglow_gl_destroy(void);
uintptr_t arcadeglow_gl_framebuffer(void);
retro_proc_address_t arcadeglow_gl_proc_address(const char *sym);

#endif
