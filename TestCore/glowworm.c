// Glowworm: a tiny neon snake game written as a libretro core.
// It ships inside ArcadeGlow as the built-in demo and doubles as an end-to-end
// test of the frontend: video (XRGB8888), audio, input and save states.
// Build: clang -O2 -dynamiclib -o arcadeglow_demo_libretro.dylib glowworm.c

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#include <math.h>
#include "../Sources/CLibretro/include/libretro_min.h"

#define W 320
#define H 240
#define CELL 10
#define GW (W / CELL)
#define GH ((H - 20) / CELL)
#define TOP 20
#define RATE 44100
#define MAXLEN (GW * GH)

static retro_environment_t env;
static retro_video_refresh_t video;
static retro_audio_sample_batch_t audio_batch;
static retro_input_poll_t input_poll;
static retro_input_state_t input_state;

static uint32_t fb[W * H];

typedef struct {
    int8_t x[MAXLEN], y[MAXLEN];
    int len, dir, next_dir, food_x, food_y, score, best, mode; // mode 0 title, 1 play, 2 over
    uint32_t frame, rng, tick;
    int beep_frames, beep_freq;
    uint16_t prev;
} State;
static State s;

static uint32_t rnd(void) { s.rng ^= s.rng << 13; s.rng ^= s.rng >> 17; s.rng ^= s.rng << 5; return s.rng; }

// 3x5 pixel font
static const char *GLYPHS = "0123456789ABCDEGHILMNOPRSTVW! ";
static const uint16_t FONT[] = {
    0x7B6F,0x2C97,0x73E7,0x72CF,0x5BC9,0x79CF,0x79EF,0x7292,0x7BEF,0x7BCF,0x2BED,0x6BAE,0x3923,0x6B6E,0x79A7,0x396B,0x5BED,0x7497,0x4927,0x5FED,0x6B6D,0x2B6A,0x6BA4,0x6BAD,0x388E,0x7492,0x5B6A,0x5BFD,0x2482,0x0000
};

static void put(int x, int y, uint32_t c) { if (x >= 0 && y >= 0 && x < W && y < H) fb[y * W + x] = c; }

static void rect(int x, int y, int w, int h, uint32_t c) {
    for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) put(x + i, y + j, c);
}

static void text(const char *str, int x, int y, int scale, uint32_t c) {
    for (; *str; str++, x += 4 * scale) {
        const char *g = strchr(GLYPHS, *str);
        if (!g) continue;
        uint16_t bits = FONT[g - GLYPHS];
        for (int row = 0; row < 5; row++)
            for (int col = 0; col < 3; col++)
                if (bits & (1 << (14 - (row * 3 + col)))) rect(x + col * scale, y + row * scale, scale, scale, c);
    }
}

static void text_center(const char *str, int y, int scale, uint32_t c) {
    int w = (int)strlen(str) * 4 * scale - scale;
    text(str, (W - w) / 2, y, scale, c);
}

static uint32_t rgb(int r, int g, int b) {
    r = r < 0 ? 0 : r > 255 ? 255 : r; g = g < 0 ? 0 : g > 255 ? 255 : g; b = b < 0 ? 0 : b > 255 ? 255 : b;
    return (uint32_t)(r << 16 | g << 8 | b);
}

static void place_food(void) {
    for (;;) {
        int fx = rnd() % GW, fy = rnd() % GH, hit = 0;
        for (int i = 0; i < s.len; i++) if (s.x[i] == fx && s.y[i] == fy) { hit = 1; break; }
        if (!hit) { s.food_x = fx; s.food_y = fy; return; }
    }
}

static void new_game(void) {
    s.len = 4; s.dir = s.next_dir = 1; s.score = 0; s.mode = 1; s.tick = 0;
    for (int i = 0; i < s.len; i++) { s.x[i] = GW / 2 - i; s.y[i] = GH / 2; }
    place_food();
}

static void beep(int freq, int frames) { s.beep_freq = freq; s.beep_frames = frames; }

static void step(void) {
    static const int dx[] = {0, 1, 0, -1}, dy[] = {-1, 0, 1, 0};
    s.dir = s.next_dir;
    int nx = s.x[0] + dx[s.dir], ny = s.y[0] + dy[s.dir];
    nx = (nx + GW) % GW; ny = (ny + GH) % GH; // wrap around the edges
    for (int i = 0; i < s.len - 1; i++) if (s.x[i] == nx && s.y[i] == ny) {
        s.mode = 2; if (s.score > s.best) s.best = s.score; beep(110, 24); return;
    }
    bool ate = nx == s.food_x && ny == s.food_y;
    if (ate && s.len < MAXLEN) s.len++;
    for (int i = s.len - 1; i > 0; i--) { s.x[i] = s.x[i - 1]; s.y[i] = s.y[i - 1]; }
    s.x[0] = nx; s.y[0] = ny;
    if (ate) { s.score++; beep(660 + (s.score % 8) * 80, 5); place_food(); }
}

static void draw(void) {
    float t = s.frame / 60.0f;
    for (int y = 0; y < H; y++) {
        uint32_t bg = rgb(8 + y / 24, 6, 18 + y / 10);
        for (int x = 0; x < W; x++) fb[y * W + x] = bg;
    }
    for (int gy = 0; gy < GH; gy++) for (int gx = 0; gx < GW; gx++)
        put(gx * CELL + CELL / 2, TOP + gy * CELL + CELL / 2, rgb(40, 30, 70));

    // HUD
    rect(0, 0, W, TOP - 2, rgb(14, 10, 28));
    rect(0, TOP - 2, W, 1, rgb(255, 70, 135));
    char buf[32];
    text("GLOWWORM", 6, 6, 2, rgb(255, 140, 66));
    int n = s.score, i = 0; char d[12];
    do { d[i++] = '0' + n % 10; n /= 10; } while (n);
    for (int k = 0; k < i; k++) buf[k] = d[i - 1 - k];
    buf[i] = 0;
    text(buf, W - 6 - i * 8, 6, 2, rgb(255, 255, 255));

    // Food pulses
    float pulse = 0.5f + 0.5f * sinf(t * 6);
    int fx = s.food_x * CELL, fy = TOP + s.food_y * CELL;
    rect(fx - 1, fy - 1, CELL + 2, CELL + 2, rgb(80 + (int)(60 * pulse), 40, 10));
    rect(fx + 1, fy + 1, CELL - 2, CELL - 2, rgb(255, 150 + (int)(60 * pulse), 60));

    // Snake: pink head fading to violet tail
    for (int k = s.len - 1; k >= 0; k--) {
        float f = s.len > 1 ? (float)k / (s.len - 1) : 0;
        uint32_t c = rgb((int)(255 - 120 * f), (int)(70 + 20 * f), (int)(135 + 120 * f));
        int px = s.x[k] * CELL, py = TOP + s.y[k] * CELL;
        rect(px + 1, py + 1, CELL - 2, CELL - 2, c);
        if (k == 0) rect(px + 3, py + 3, CELL - 6, CELL - 6, rgb(255, 230, 240));
    }

    if (s.mode == 0) {
        rect(40, 80, 240, 90, rgb(14, 10, 28));
        text_center("GLOWWORM", 92, 4, rgb(255, 70, 135));
        if ((s.frame / 30) % 2 == 0) text_center("PRESS START", 132, 2, rgb(255, 255, 255));
        text_center("ARROWS OR D PAD", 152, 1, rgb(150, 130, 200));
    } else if (s.mode == 2) {
        rect(50, 84, 220, 80, rgb(14, 10, 28));
        text_center("GAME OVER", 96, 3, rgb(255, 140, 66));
        if ((s.frame / 30) % 2 == 0) text_center("PRESS START", 132, 2, rgb(255, 255, 255));
    }
}

static void run_audio(void) {
    static int16_t buf[RATE / 60 * 2 + 4];
    int frames = RATE / 60 + ((s.frame % 5 == 0) ? 0 : 0);
    static double phase = 0;
    for (int i = 0; i < frames; i++) {
        int16_t v = 0;
        if (s.beep_frames > 0) {
            phase += (double)s.beep_freq / RATE;
            if (phase >= 1) phase -= 1;
            v = phase < 0.5 ? 2400 : -2400;
        }
        buf[i * 2] = buf[i * 2 + 1] = v;
    }
    if (s.beep_frames > 0) s.beep_frames--;
    audio_batch(buf, frames);
}

// ---- libretro API ----

unsigned retro_api_version(void) { return RETRO_API_VERSION; }
void retro_set_environment(retro_environment_t cb) {
    env = cb;
    bool no_game = true;
    env(18 /* SET_SUPPORT_NO_GAME */, &no_game);
}
void retro_set_video_refresh(retro_video_refresh_t cb) { video = cb; }
void retro_set_audio_sample(retro_audio_sample_t cb) { (void)cb; }
void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { audio_batch = cb; }
void retro_set_input_poll(retro_input_poll_t cb) { input_poll = cb; }
void retro_set_input_state(retro_input_state_t cb) { input_state = cb; }
void retro_set_controller_port_device(unsigned port, unsigned device) { (void)port; (void)device; }

void retro_init(void) { memset(&s, 0, sizeof s); s.rng = 0x2545F491; }
void retro_deinit(void) {}

void retro_get_system_info(struct retro_system_info *info) {
    memset(info, 0, sizeof *info);
    info->library_name = "Glowworm";
    info->library_version = "1.0";
    info->valid_extensions = "";
    info->need_fullpath = false;
}

void retro_get_system_av_info(struct retro_system_av_info *info) {
    info->geometry = (struct retro_game_geometry){ W, H, W, H, 4.0f / 3.0f };
    info->timing = (struct retro_system_timing){ 60.0, RATE };
}

bool retro_load_game(const struct retro_game_info *game) {
    (void)game;
    enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_XRGB8888;
    if (!env(10 /* SET_PIXEL_FORMAT */, &fmt)) return false;
    s.mode = 0;
    new_game();
    s.mode = 0;
    return true;
}
bool retro_load_game_special(unsigned type, const struct retro_game_info *info, size_t num) { (void)type; (void)info; (void)num; return false; }
void retro_unload_game(void) {}
unsigned retro_get_region(void) { return 0; }
void retro_reset(void) { new_game(); s.mode = 0; }

void retro_run(void) {
    input_poll();
    uint16_t pad = 0;
    for (unsigned b = 0; b < 16; b++) if (input_state(0, RETRO_DEVICE_JOYPAD, 0, b)) pad |= 1 << b;
    uint16_t pressed = pad & ~s.prev;
    s.prev = pad;
    s.rng += pad;

    enum { B = 0, START = 3, UP = 4, DOWN = 5, LEFT = 6, RIGHT = 7, A = 8 };
    if (s.mode != 1 && (pressed & ((1 << START) | (1 << A) | (1 << B)))) { new_game(); beep(880, 6); }
    if (s.mode == 1) {
        if ((pad & (1 << UP)) && s.dir != 2) s.next_dir = 0;
        else if ((pad & (1 << DOWN)) && s.dir != 0) s.next_dir = 2;
        else if ((pad & (1 << LEFT)) && s.dir != 1) s.next_dir = 3;
        else if ((pad & (1 << RIGHT)) && s.dir != 3) s.next_dir = 1;
        int speed = 7 - s.score / 6; if (speed < 3) speed = 3;
        if (++s.tick % speed == 0) step();
    }
    s.frame++;
    draw();
    video(fb, W, H, W * sizeof(uint32_t));
    run_audio();
}

size_t retro_serialize_size(void) { return sizeof(State); }
bool retro_serialize(void *data, size_t size) { if (size < sizeof s) return false; memcpy(data, &s, sizeof s); return true; }
bool retro_unserialize(const void *data, size_t size) { if (size < sizeof s) return false; memcpy(&s, data, sizeof s); return true; }
void retro_cheat_reset(void) {}
void retro_cheat_set(unsigned i, bool e, const char *c) { (void)i; (void)e; (void)c; }
void *retro_get_memory_data(unsigned id) { (void)id; return NULL; }
size_t retro_get_memory_size(unsigned id) { (void)id; return 0; }
