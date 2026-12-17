// Offscreen OpenGL context for libretro cores that render with the GPU
// (mupen64plus-next for N64, PPSSPP for PSP). The core draws into our FBO;
// each frame we read it back and hand it to the Metal display path.
//
// OpenGL is deprecated on macOS but still ships (4.1 core), and it's what
// these cores speak. Everything here runs on the emulation thread.
#define GL_SILENCE_DEPRECATION 1
#include "libretro_min.h"
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

static CGLContextObj ctx;
static GLuint fbo, color_tex, depth_rb;
static unsigned fb_width, fb_height;
static void *gl_lib;
static uint8_t *scratch;
static size_t scratch_size;

bool arcadeglow_gl_create(bool core_profile, bool depth, bool stencil, unsigned width, unsigned height) {
    CGLPixelFormatAttribute attrs[] = {
        kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)(core_profile ? kCGLOGLPVersion_3_2_Core : kCGLOGLPVersion_Legacy),
        kCGLPFAAccelerated,
        kCGLPFAColorSize, 24,
        kCGLPFAAlphaSize, 8,
        kCGLPFADepthSize, 24,
        kCGLPFAStencilSize, 8,
        kCGLPFAAllowOfflineRenderers,
        0
    };
    CGLPixelFormatObj pf = NULL;
    GLint count = 0;
    if (CGLChoosePixelFormat(attrs, &pf, &count) != kCGLNoError || !pf) {
        fprintf(stderr, "[arcadeglow:gl] no pixel format\n");
        return false;
    }
    CGLError err = CGLCreateContext(pf, NULL, &ctx);
    CGLDestroyPixelFormat(pf);
    if (err != kCGLNoError) { fprintf(stderr, "[arcadeglow:gl] context failed: %d\n", err); return false; }
    CGLSetCurrentContext(ctx);

    if (!gl_lib) gl_lib = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_LAZY | RTLD_LOCAL);

    fb_width = width ? width : 640;
    fb_height = height ? height : 480;

    glGenTextures(1, &color_tex);
    glBindTexture(GL_TEXTURE_2D, color_tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, (GLsizei)fb_width, (GLsizei)fb_height, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, NULL);
    glBindTexture(GL_TEXTURE_2D, 0);

    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, color_tex, 0);
    if (depth || stencil) {
        glGenRenderbuffers(1, &depth_rb);
        glBindRenderbuffer(GL_RENDERBUFFER, depth_rb);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, (GLsizei)fb_width, (GLsizei)fb_height);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, depth_rb);
        glBindRenderbuffer(GL_RENDERBUFFER, 0);
    }
    GLenum status = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (status != GL_FRAMEBUFFER_COMPLETE) {
        fprintf(stderr, "[arcadeglow:gl] framebuffer incomplete: 0x%x\n", status);
        arcadeglow_gl_destroy();
        return false;
    }
    fprintf(stderr, "[arcadeglow:gl] %s, %ux%u FBO\n", (const char *)glGetString(GL_VERSION), fb_width, fb_height);
    return true;
}

void arcadeglow_gl_make_current(void) {
    if (ctx) CGLSetCurrentContext(ctx);
}

uintptr_t arcadeglow_gl_framebuffer(void) { return fbo; }

retro_proc_address_t arcadeglow_gl_proc_address(const char *sym) {
    if (!gl_lib || !sym) return NULL;
    return (retro_proc_address_t)dlsym(gl_lib, sym);
}

bool arcadeglow_gl_read(void *dst, unsigned width, unsigned height, bool bottom_left_origin) {
    if (!ctx || !width || !height) return false;
    if (width > fb_width) width = fb_width;
    if (height > fb_height) height = fb_height;
    size_t row = (size_t)width * 4, need = row * height;
    if (scratch_size < need) { free(scratch); scratch = malloc(need); scratch_size = need; }
    if (!scratch) return false;

    GLint prev = 0;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &prev);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, fbo);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glPixelStorei(GL_PACK_ROW_LENGTH, 0);
    glReadPixels(0, 0, (GLsizei)width, (GLsizei)height, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, scratch);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint)prev);

    // glReadPixels returns the bottom row first; the display wants the top row first.
    uint8_t *out = dst;
    for (unsigned y = 0; y < height; y++) {
        unsigned src_y = bottom_left_origin ? (height - 1 - y) : y;
        memcpy(out + (size_t)y * row, scratch + (size_t)src_y * row, row);
    }
    return true;
}

void arcadeglow_gl_destroy(void) {
    if (!ctx) return;
    CGLSetCurrentContext(ctx);
    if (depth_rb) glDeleteRenderbuffers(1, &depth_rb);
    if (color_tex) glDeleteTextures(1, &color_tex);
    if (fbo) glDeleteFramebuffers(1, &fbo);
    depth_rb = color_tex = fbo = 0;
    CGLSetCurrentContext(NULL);
    CGLDestroyContext(ctx);
    ctx = NULL;
    free(scratch); scratch = NULL; scratch_size = 0;
}
