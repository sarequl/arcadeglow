// OpenGL test core: exercises ArcadeGlow's hardware-render path (the one N64 and
// PSP cores use). Draws a red bar along the TOP edge, a green bar along the LEFT
// edge and a spinning triangle in the middle, so orientation bugs are obvious.
// Build: clang -O2 -dynamiclib -framework OpenGL -o gltest_libretro.dylib gltest.c
#define GL_SILENCE_DEPRECATION 1
#include <OpenGL/gl3.h>
#include <math.h>
#include <string.h>
#include <stdio.h>
#include "../Sources/CLibretro/include/libretro_min.h"

#define W 640
#define H 480

static retro_environment_t env;
static retro_video_refresh_t video;
static retro_input_poll_t input_poll;
static retro_audio_sample_batch_t audio_batch;
static struct retro_hw_render_callback hw;
static GLuint prog, vao, vbo;
static unsigned frame;

static const char *VS =
    "#version 150\n in vec2 pos; in vec3 col; out vec3 c; uniform float t;\n"
    "void main(){ float s=sin(t), k=cos(t); c=col; gl_Position=vec4(pos.x*k-pos.y*s, pos.x*s+pos.y*k, 0, 1); }\n";
static const char *FS = "#version 150\n in vec3 c; out vec4 o; void main(){ o=vec4(c,1); }\n";

static void context_reset(void) {
    if (!hw.get_proc_address("glClear")) fprintf(stderr, "[gltest] get_proc_address failed\n");
    GLuint vs = glCreateShader(GL_VERTEX_SHADER), fs = glCreateShader(GL_FRAGMENT_SHADER);
    glShaderSource(vs, 1, &VS, NULL); glCompileShader(vs);
    glShaderSource(fs, 1, &FS, NULL); glCompileShader(fs);
    prog = glCreateProgram();
    glAttachShader(prog, vs); glAttachShader(prog, fs);
    glBindAttribLocation(prog, 0, "pos"); glBindAttribLocation(prog, 1, "col");
    glLinkProgram(prog);
    float tri[] = { 0, .6f, 1, .3f, .55f,  -.52f, -.3f, .4f, .4f, 1,  .52f, -.3f, 1, .6f, .2f };
    glGenVertexArrays(1, &vao); glBindVertexArray(vao);
    glGenBuffers(1, &vbo); glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof tri, tri, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0); glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 20, (void *)0);
    glEnableVertexAttribArray(1); glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 20, (void *)8);
    fprintf(stderr, "[gltest] context_reset ok: %s\n", glGetString(GL_VERSION));
}

unsigned retro_api_version(void) { return RETRO_API_VERSION; }
void retro_set_environment(retro_environment_t cb) { env = cb; bool t = true; env(18, &t); }
void retro_set_video_refresh(retro_video_refresh_t cb) { video = cb; }
void retro_set_audio_sample(retro_audio_sample_t cb) { (void)cb; }
void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { audio_batch = cb; }
void retro_set_input_poll(retro_input_poll_t cb) { input_poll = cb; }
void retro_set_input_state(retro_input_state_t cb) { (void)cb; }
void retro_set_controller_port_device(unsigned p, unsigned d) { (void)p; (void)d; }
void retro_init(void) {}
void retro_deinit(void) {}
void retro_get_system_info(struct retro_system_info *i) { memset(i, 0, sizeof *i); i->library_name = "GLTest"; i->library_version = "1"; }
void retro_get_system_av_info(struct retro_system_av_info *i) {
    i->geometry = (struct retro_game_geometry){ W, H, W, H, 4.0f / 3.0f };
    i->timing = (struct retro_system_timing){ 60.0, 44100 };
}
bool retro_load_game(const struct retro_game_info *g) {
    (void)g;
    enum retro_pixel_format f = RETRO_PIXEL_FORMAT_XRGB8888; env(10, &f);
    memset(&hw, 0, sizeof hw);
    hw.context_type = RETRO_HW_CONTEXT_OPENGL_CORE;
    hw.version_major = 3; hw.version_minor = 3;
    hw.context_reset = context_reset;
    hw.depth = true; hw.bottom_left_origin = true;
    return env(14, &hw);
}
bool retro_load_game_special(unsigned t, const struct retro_game_info *i, size_t n) { (void)t; (void)i; (void)n; return false; }
void retro_unload_game(void) {}
unsigned retro_get_region(void) { return 0; }
void retro_reset(void) {}

void retro_run(void) {
    input_poll();
    glBindFramebuffer(GL_FRAMEBUFFER, (GLuint)hw.get_current_framebuffer());
    glViewport(0, 0, W, H);
    glDisable(GL_SCISSOR_TEST);
    glClearColor(0.08f, 0.04f, 0.16f, 1); glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, H - 40, W, 40); glClearColor(1, 0.15f, 0.3f, 1); glClear(GL_COLOR_BUFFER_BIT); // top (GL origin is bottom-left)
    glScissor(0, 0, 40, H); glClearColor(0.2f, 1, 0.4f, 1); glClear(GL_COLOR_BUFFER_BIT);       // left
    glDisable(GL_SCISSOR_TEST);
    glUseProgram(prog);
    glUniform1f(glGetUniformLocation(prog, "t"), frame++ / 60.0f);
    glBindVertexArray(vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    video(RETRO_HW_FRAME_BUFFER_VALID, W, H, 0);
    static int16_t silence[735 * 2];
    audio_batch(silence, 735);
}

size_t retro_serialize_size(void) { return 0; }
bool retro_serialize(void *d, size_t s) { (void)d; (void)s; return false; }
bool retro_unserialize(const void *d, size_t s) { (void)d; (void)s; return false; }
void retro_cheat_reset(void) {}
void retro_cheat_set(unsigned i, bool e, const char *c) { (void)i; (void)e; (void)c; }
void *retro_get_memory_data(unsigned id) { (void)id; return NULL; }
size_t retro_get_memory_size(unsigned id) { (void)id; return 0; }
