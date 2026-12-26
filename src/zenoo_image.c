// ==========================================
// テクスチャ & 画像 (Texture & Image) 実装
// ==========================================
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

#include "zenoo_internal.h"

static void (*s_gc_callback)(void) = NULL;
static int s_default_texture_filter = ZEN_FILTER_NEAREST;

void zen_set_gc_trigger_callback(void (*callback)(void)) {
    s_gc_callback = callback;
}

void* zen__alloc(size_t size) {
    void* p = calloc(1, size);
    if (!p && s_gc_callback) {
        s_gc_callback();
        p = calloc(1, size);
    }
    return p;
}

// ------------------------------------------
// テクスチャ実体操作
// ------------------------------------------
ZenTexture* zen_texture_create(int width, int height) {
    if (width <= 0 || height <= 0) return NULL;
    zen_ensure_context();

    ZenTexture* tex = (ZenTexture*)zen__alloc(sizeof(ZenTexture));
    if (!tex) return NULL;

    tex->width = width;
    tex->height = height;
    tex->ref_count = 1;

    glGenTextures(1, &tex->id);
    if (!tex->id && s_gc_callback) {
        s_gc_callback();
        glGenTextures(1, &tex->id);
    }

    return tex;
}

void zen_texture_release(ZenTexture* texture) {
    if (!texture) return;
    texture->ref_count--;
    if (texture->ref_count <= 0) {
        if (texture->id && zen__window() != NULL) {
            glDeleteTextures(1, &texture->id);
        }
        free(texture);
    }
}

void zen__texture_release(ZenTexture* texture) {
    zen_texture_release(texture);
}

// ------------------------------------------
// フィルタ設定
// ------------------------------------------
void zen_set_default_texture_filter(int filter) {
    s_default_texture_filter = filter;
}

int zen_get_default_texture_filter(void) {
    return s_default_texture_filter;
}

void zen_image_set_filter(ZenImage* image, int filter) {
    if (!image || !image->texture || !image->texture->id) return;
    image->texture->filter = filter;
    GLint gl_f = (filter == ZEN_FILTER_NEAREST) ? GL_NEAREST : GL_LINEAR;
    glBindTexture(GL_TEXTURE_2D, image->texture->id);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, gl_f);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, gl_f);
}

int zen_image_get_filter(const ZenImage* image) {
    if (!image || !image->texture) return ZEN_FILTER_NEAREST;
    return image->texture->filter;
}

void zen_image_set_texture_filter(ZenImage* image, int filter) {
    zen_image_set_filter(image, filter);
}

int zen_image_get_texture_filter(const ZenImage* image) {
    return zen_image_get_filter(image);
}

void zen_image_set_wrap(ZenImage* image, int wrap) {
    if (!image || !image->texture || !image->texture->id) return;
    int normalized = (wrap == ZEN_WRAP_REPEAT) ? ZEN_WRAP_REPEAT : ZEN_WRAP_CLAMP;
    image->texture->wrap = normalized;
    GLint gl_w = (normalized == ZEN_WRAP_REPEAT) ? GL_REPEAT : GL_CLAMP_TO_EDGE;
    glBindTexture(GL_TEXTURE_2D, image->texture->id);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, gl_w);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, gl_w);
}

int zen_image_get_wrap(const ZenImage* image) {
    if (!image || !image->texture) return ZEN_WRAP_CLAMP;
    return image->texture->wrap;
}

void zen_image_set_depth(ZenImage* image, int enabled) {
    if (!image) return;
    int flag = enabled ? 1 : 0;
    if (image->has_depth == flag) return;
    image->has_depth = flag;
    if (!flag && zen__window() != NULL) {
        if (image->depth_rbo) {
            if (image->has_fbo) {
                GLint prev_fbo = 0;
                glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prev_fbo);
                glBindFramebuffer(GL_FRAMEBUFFER, image->fbo);
                glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, 0);
                glBindFramebuffer(GL_FRAMEBUFFER, (GLuint)prev_fbo);
            }
            glDeleteRenderbuffers(1, &image->depth_rbo);
            image->depth_rbo = 0;
        }
        if (image->msaa_depth_rbo) {
            if (image->msaa_fbo) {
                GLint prev_fbo = 0;
                glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prev_fbo);
                glBindFramebuffer(GL_FRAMEBUFFER, image->msaa_fbo);
                glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, 0);
                glBindFramebuffer(GL_FRAMEBUFFER, (GLuint)prev_fbo);
            }
            glDeleteRenderbuffers(1, &image->msaa_depth_rbo);
            image->msaa_depth_rbo = 0;
        }
    }
}

int zen_image_has_depth(const ZenImage* image) {
    return image ? image->has_depth : 0;
}

void zen_image_replace_texture(ZenImage* dst, ZenImage* src) {
    if (!dst || !src || !src->texture) return;
    if (dst->texture == src->texture) return;

    if (zen__window() != NULL) {
        if (dst->has_fbo) {
            glDeleteFramebuffers(1, &dst->fbo);
        }
        if (dst->msaa_fbo) {
            glDeleteFramebuffers(1, &dst->msaa_fbo);
        }
        if (dst->msaa_rbo) {
            glDeleteRenderbuffers(1, &dst->msaa_rbo);
        }
        if (dst->depth_rbo) {
            glDeleteRenderbuffers(1, &dst->depth_rbo);
        }
        if (dst->msaa_depth_rbo) {
            glDeleteRenderbuffers(1, &dst->msaa_depth_rbo);
        }
    }
    dst->fbo = 0;
    dst->has_fbo = 0;
    dst->msaa_fbo = 0;
    dst->msaa_rbo = 0;
    dst->depth_rbo = 0;
    dst->msaa_depth_rbo = 0;

    if (dst->texture) {
        zen_texture_release(dst->texture);
    }
    if (dst->pixels) {
        free(dst->pixels);
        dst->pixels = NULL;
    }

    dst->texture = src->texture;
    dst->texture->ref_count++;
    dst->x = src->x;
    dst->y = src->y;
    dst->width = src->width;
    dst->height = src->height;
    dst->cpu_dirty = 1;
    dst->gpu_dirty = 0;
}

// ------------------------------------------
// 画像生成 & ロード & 破棄
// ------------------------------------------
ZenImage* zen_image_create_format(int width, int height, int format) {
    if (width <= 0 || height <= 0) return NULL;

    ZenTexture* tex = zen_texture_create(width, height);
    if (!tex) return NULL;
    int init_filter = (format == ZEN_IMAGE_FORMAT_R8) ? ZEN_FILTER_LINEAR : s_default_texture_filter;
    tex->filter = init_filter;
    tex->format = (format == ZEN_IMAGE_FORMAT_R8) ? ZEN_IMAGE_FORMAT_R8 : ZEN_IMAGE_FORMAT_RGBA;

    GLint gl_f = (init_filter == ZEN_FILTER_NEAREST) ? GL_NEAREST : GL_LINEAR;
    glBindTexture(GL_TEXTURE_2D, tex->id);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, gl_f);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, gl_f);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    if (format == ZEN_IMAGE_FORMAT_R8) {
        unsigned char* clear_buf = (unsigned char*)calloc(1, (size_t)width * (size_t)height);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, width, height, 0, GL_RED, GL_UNSIGNED_BYTE, clear_buf);
        if (clear_buf) free(clear_buf);
    } else {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    }

    ZenImage* img = (ZenImage*)zen__alloc(sizeof(ZenImage));
    if (!img) {
        zen_texture_release(tex);
        return NULL;
    }

    img->texture = tex;
    img->x = 0;
    img->y = 0;
    img->width = width;
    img->height = height;

    img->pixels = NULL;
    img->cpu_dirty = 1;
    img->gpu_dirty = 0;

    return img;
}

ZenImage* zen_image_create(int width, int height) {
    return zen_image_create_format(width, height, ZEN_IMAGE_FORMAT_RGBA);
}

ZenImage* zen_image_create_msaa(int width, int height, int samples) {
    if (width <= 0 || height <= 0) return NULL;
    zen_ensure_context();

    if (zen__is_wsl_d3d12()) {
        return zen_image_create_format(width, height, ZEN_IMAGE_FORMAT_RGBA);
    }

    static GLint s_max_samples = 0;
    if (s_max_samples <= 0) {
        glGetIntegerv(GL_MAX_SAMPLES, &s_max_samples);
        if (s_max_samples < 2) s_max_samples = 2;
    }

    if (samples > s_max_samples) {
        samples = (int)s_max_samples;
    } else if (samples < 2) {
        samples = (samples > 0) ? 2 : 0;
    }

    ZenImage* img = zen_image_create_format(width, height, ZEN_IMAGE_FORMAT_RGBA);
    if (!img) return NULL;
    img->msaa_samples = samples;
    return img;
}

ZenImage* zen_image_create_from_pixels(int width, int height, const uint32_t* pixels) {
    if (width <= 0 || height <= 0 || !pixels) return NULL;

    ZenTexture* tex = zen_texture_create(width, height);
    if (!tex) return NULL;
    tex->filter = s_default_texture_filter;

    GLint gl_f = (s_default_texture_filter == ZEN_FILTER_NEAREST) ? GL_NEAREST : GL_LINEAR;
    glBindTexture(GL_TEXTURE_2D, tex->id);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, gl_f);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, gl_f);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);

    ZenImage* img = (ZenImage*)zen__alloc(sizeof(ZenImage));
    if (!img) {
        zen_texture_release(tex);
        return NULL;
    }

    img->texture = tex;
    img->x = 0;
    img->y = 0;
    img->width = width;
    img->height = height;

    img->pixels = (uint32_t*)malloc((size_t)width * (size_t)height * sizeof(uint32_t));
    if (img->pixels) {
        memcpy(img->pixels, pixels, (size_t)width * (size_t)height * sizeof(uint32_t));
    }
    img->cpu_dirty = 0;
    img->gpu_dirty = 0;

    return img;
}

ZenImage* zen_image_sub_image(ZenImage* parent, int x, int y, int width, int height) {
    if (!parent || !parent->texture || width <= 0 || height <= 0) return NULL;
    int px = parent->x + x;
    int py = parent->y + y;
    if (px < 0 || py < 0 || px + width > parent->texture->width || py + height > parent->texture->height) return NULL;
    if (parent->gpu_dirty) {
        zen_image_sync_to_gpu(parent);
    }

    ZenImage* img = (ZenImage*)zen__alloc(sizeof(ZenImage));
    if (!img) return NULL;

    img->texture = parent->texture;
    img->texture->ref_count++;
    img->x = parent->x + x;
    img->y = parent->y + y;
    img->width = width;
    img->height = height;

    return img;
}

ZenImage* zen_image_load(const char* filepath) {
    if (!filepath) return NULL;

    int w, h, channels;
    stbi_set_flip_vertically_on_load(0);
    unsigned char* data = stbi_load(filepath, &w, &h, &channels, 4);
    if (!data) {
        fprintf(stderr, "[Zenoo Image] Failed to load image: %s (%s)\n", filepath, stbi_failure_reason());
        return NULL;
    }

    ZenImage* img = zen_image_create_from_pixels(w, h, (const uint32_t*)data);
    stbi_image_free(data);
    return img;
}

void zen_image_destroy(ZenImage* image) {
    if (!image) return;

    zen_batch_on_image_destroy(image);

    if (zen__gfx_render_target() == image) {
        zen_set_render_target(NULL);
    }

    if (zen__window() != NULL) {
        if (image->has_fbo) {
            glDeleteFramebuffers(1, &image->fbo);
        }
        if (image->msaa_fbo) {
            glDeleteFramebuffers(1, &image->msaa_fbo);
        }
        if (image->msaa_rbo) {
            glDeleteRenderbuffers(1, &image->msaa_rbo);
        }
        if (image->depth_rbo) {
            glDeleteRenderbuffers(1, &image->depth_rbo);
        }
        if (image->msaa_depth_rbo) {
            glDeleteRenderbuffers(1, &image->msaa_depth_rbo);
        }
    }
    image->fbo = 0;
    image->has_fbo = 0;
    image->msaa_fbo = 0;
    image->msaa_rbo = 0;
    image->depth_rbo = 0;
    image->msaa_depth_rbo = 0;
    if (image->texture) {
        zen_texture_release(image->texture);
        image->texture = NULL;
    }
    if (image->pixels) {
        free(image->pixels);
        image->pixels = NULL;
    }
    free(image);
}

// ------------------------------------------
// プロパティ取得
// ------------------------------------------
void zen_image_get_size(const ZenImage* image, int* width, int* height) {
    if (!image) {
        if (width) *width = 0;
        if (height) *height = 0;
        return;
    }
    if (width) *width = image->width;
    if (height) *height = image->height;
}

void zen_image_get_bounds(const ZenImage* image, int* x, int* y, int* w, int* h) {
    if (!image) {
        if (x) *x = 0; if (y) *y = 0; if (w) *w = 0; if (h) *h = 0;
        return;
    }
    if (x) *x = image->x;
    if (y) *y = image->y;
    if (w) *w = image->width;
    if (h) *h = image->height;
}

void zen_image_get_texture_size(const ZenImage* image, int* tex_w, int* tex_h) {
    if (!image || !image->texture) {
        if (tex_w) *tex_w = 0; if (tex_h) *tex_h = 0;
        return;
    }
    if (tex_w) *tex_w = image->texture->width;
    if (tex_h) *tex_h = image->texture->height;
}

void zen_image_get_uv(const ZenImage* image, float* u, float* v, float* uw, float* vh) {
    if (!image || !image->texture || image->texture->width <= 0 || image->texture->height <= 0) {
        if (u) *u = 0.0f; if (v) *v = 0.0f; if (uw) *uw = 1.0f; if (vh) *vh = 1.0f;
        return;
    }
    float tw = (float)image->texture->width;
    float th = (float)image->texture->height;
    if (u)  *u  = (float)image->x / tw;
    if (v)  *v  = (float)image->y / th;
    if (uw) *uw = (float)image->width / tw;
    if (vh) *vh = (float)image->height / th;
}

uint32_t zen_image_get_texture_id(const ZenImage* image) {
    return (image && image->texture) ? (uint32_t)image->texture->id : 0;
}

// ------------------------------------------
// ピクセル直接アクセス & 保存 & 複製
// ------------------------------------------
#ifdef _WIN32
#define zen_strcasecmp _stricmp
#else
#include <strings.h>
#define zen_strcasecmp strcasecmp
#endif

static void zen__ensure_cpu_pixels(ZenImage* img) {
    if (!img || !img->texture || img->width <= 0 || img->height <= 0) return;
    if (zen_batch_has_pending_draws(img)) {
        img->cpu_dirty = 1;
        zen_batch_flush_image(img);
    }
    if (!img->pixels) {
        img->pixels = (uint32_t*)calloc((size_t)img->width * (size_t)img->height, sizeof(uint32_t));
        img->cpu_dirty = 1;
    }
    if (img->cpu_dirty) {
        zen_ensure_context();
        GLint prev_fbo = 0;
        glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prev_fbo);

        if (img->msaa_samples > 0 && img->msaa_fbo != 0) {
            zen_image_resolve_msaa(img);
        }

        if (!img->has_fbo) {
            glGenFramebuffers(1, &img->fbo);
            glBindFramebuffer(GL_FRAMEBUFFER, img->fbo);
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, img->texture->id, 0);
            img->has_fbo = 1;
        } else {
            glBindFramebuffer(GL_FRAMEBUFFER, img->fbo);
        }

        int tw = img->texture->width;
        int th = img->texture->height;
        int rx0 = (img->x < 0) ? 0 : img->x;
        int ry0 = (img->y < 0) ? 0 : img->y;
        int rx1 = (img->x + img->width > tw) ? tw : (img->x + img->width);
        int ry1 = (img->y + img->height > th) ? th : (img->y + img->height);
        int rw = rx1 - rx0;
        int rh = ry1 - ry0;

        if (rw <= 0 || rh <= 0) {
            memset(img->pixels, 0, (size_t)img->width * (size_t)img->height * sizeof(uint32_t));
        } else if (img->texture->format == ZEN_IMAGE_FORMAT_R8) {
            if (rw != img->width || rh != img->height) {
                memset(img->pixels, 0, (size_t)img->width * (size_t)img->height * sizeof(uint32_t));
            }
            uint32_t* temp = (uint32_t*)malloc((size_t)rw * (size_t)rh * sizeof(uint32_t));
            if (temp) {
                glReadPixels(rx0, ry0, rw, rh, GL_RGBA, GL_UNSIGNED_BYTE, temp);
                int dst_ox = rx0 - img->x;
                int dst_oy = ry0 - img->y;
                for (int r = 0; r < rh; r++) {
                    for (int c = 0; c < rw; c++) {
                        uint32_t v = temp[r * rw + c] & 0xFFu;
                        img->pixels[(dst_oy + r) * img->width + (dst_ox + c)] = 0xFF000000u | (v << 16) | (v << 8) | v;
                    }
                }
                free(temp);
            }
        } else if (rx0 == img->x && ry0 == img->y && rw == img->width && rh == img->height) {
            glReadPixels(img->x, img->y, img->width, img->height, GL_RGBA, GL_UNSIGNED_BYTE, img->pixels);
        } else {
            memset(img->pixels, 0, (size_t)img->width * (size_t)img->height * sizeof(uint32_t));
            uint32_t* temp = (uint32_t*)malloc((size_t)rw * (size_t)rh * sizeof(uint32_t));
            if (temp) {
                glReadPixels(rx0, ry0, rw, rh, GL_RGBA, GL_UNSIGNED_BYTE, temp);
                int dst_ox = rx0 - img->x;
                int dst_oy = ry0 - img->y;
                for (int r = 0; r < rh; r++) {
                    memcpy(&img->pixels[(dst_oy + r) * img->width + dst_ox], &temp[r * rw], (size_t)rw * sizeof(uint32_t));
                }
                free(temp);
            }
        }

        glBindFramebuffer(GL_FRAMEBUFFER, prev_fbo);
        img->cpu_dirty = 0;
    }
}

void zen_image_sync_to_gpu(ZenImage* img) {
    if (!img || !img->texture || !img->gpu_dirty || !img->pixels) return;
    zen_ensure_context();
    glBindTexture(GL_TEXTURE_2D, img->texture->id);
    if (img->texture->format == ZEN_IMAGE_FORMAT_R8) {
        size_t count = (size_t)img->width * (size_t)img->height;
        unsigned char* temp = (unsigned char*)malloc(count);
        if (temp) {
            for (size_t i = 0; i < count; i++) {
                temp[i] = (unsigned char)(img->pixels[i] & 0xFFu);
            }
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
            glTexSubImage2D(GL_TEXTURE_2D, 0, img->x, img->y, img->width, img->height, GL_RED, GL_UNSIGNED_BYTE, temp);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            free(temp);
        }
    } else {
        glTexSubImage2D(GL_TEXTURE_2D, 0, img->x, img->y, img->width, img->height, GL_RGBA, GL_UNSIGNED_BYTE, img->pixels);
    }
    img->gpu_dirty = 0;
}

uint32_t zen_image_get_pixel(ZenImage* img, int x, int y) {
    if (!img || x < 0 || y < 0 || x >= img->width || y >= img->height) return 0;
    zen__ensure_cpu_pixels(img);
    if (!img->pixels) return 0;
    return img->pixels[y * img->width + x];
}

void zen_image_set_pixel(ZenImage* img, int x, int y, uint32_t color) {
    if (!img || x < 0 || y < 0 || x >= img->width || y >= img->height) return;
    zen__ensure_cpu_pixels(img);
    if (!img->pixels) return;
    img->pixels[y * img->width + x] = color;
    img->gpu_dirty = 1;
}

void zen_image_get_pixels(ZenImage* img, uint32_t* out_pixels) {
    if (!img || !out_pixels) return;
    zen__ensure_cpu_pixels(img);
    if (!img->pixels) return;
    memcpy(out_pixels, img->pixels, (size_t)img->width * (size_t)img->height * sizeof(uint32_t));
}

void zen_image_set_pixels(ZenImage* img, const uint32_t* in_pixels) {
    if (!img || !in_pixels) return;
    if (!img->pixels) {
        img->pixels = (uint32_t*)calloc((size_t)img->width * (size_t)img->height, sizeof(uint32_t));
    }
    if (img->pixels) {
        memcpy(img->pixels, in_pixels, (size_t)img->width * (size_t)img->height * sizeof(uint32_t));
    }
    img->cpu_dirty = 0;
    img->gpu_dirty = 1;
    zen_image_sync_to_gpu(img);
}

ZenImage* zen_image_clone(const ZenImage* src) {
    if (!src || !src->texture || src->width <= 0 || src->height <= 0) return NULL;
    zen_ensure_context();

    zen__ensure_cpu_pixels((ZenImage*)src);
    if (!src->pixels) return NULL;

    ZenImage* clone = zen_image_create_from_pixels(src->width, src->height, src->pixels);
    if (!clone) return NULL;

    if (src->texture) {
        zen_image_set_filter(clone, src->texture->filter);
    }
    return clone;
}

int zen_image_save(ZenImage* img, const char* filepath) {
    if (!img || !filepath) return 0;
    zen__ensure_cpu_pixels(img);
    if (!img->pixels) return 0;

    const char* ext = strrchr(filepath, '.');
    if (ext && (zen_strcasecmp(ext, ".bmp") == 0)) {
        return stbi_write_bmp(filepath, img->width, img->height, 4, img->pixels) ? 1 : 0;
    } else if (ext && (zen_strcasecmp(ext, ".tga") == 0)) {
        return stbi_write_tga(filepath, img->width, img->height, 4, img->pixels) ? 1 : 0;
    } else if (ext && (zen_strcasecmp(ext, ".jpg") == 0 || zen_strcasecmp(ext, ".jpeg") == 0)) {
        return stbi_write_jpg(filepath, img->width, img->height, 4, img->pixels, 90) ? 1 : 0;
    } else {
        return stbi_write_png(filepath, img->width, img->height, 4, img->pixels, img->width * 4) ? 1 : 0;
    }
}
