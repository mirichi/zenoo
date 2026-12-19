/*
 * AUTO-GENERATED FILE — DO NOT EDIT DIRECTLY.
 * Generated from ext/spinel/zenoo_synth_ffi.rb by tools/generate_cruby_ext.rb
 */
#include <ruby.h>
#include <stdint.h>
#include "../../include/zenoo_audio_host.h"
#include "zenoo_synth.h"


static VALUE cruby_zen_ffi_synth_pcm_create_memory(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3) {
    (void)self;
    VALUE s_arg0 = arg0; const void* c_arg0 = NULL;
    if (!NIL_P(s_arg0)) { StringValue(s_arg0); c_arg0 = (const void*)RSTRING_PTR(s_arg0); }
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    void* ret = (void*)(zen_ffi_synth_pcm_create_memory(c_arg0, c_arg1, c_arg2, c_arg3));
    return (ret) ? ULL2NUM((unsigned long long)(uintptr_t)(ret)) : Qnil;
}

static VALUE cruby_zen_synth_pcm_load_file(VALUE self, VALUE arg0) {
    (void)self;
    VALUE s_arg0 = arg0; const char* c_arg0 = NIL_P(s_arg0) ? NULL : StringValueCStr(s_arg0);
    void* ret = (void*)(zen_synth_pcm_load_file(c_arg0));
    return (ret) ? ULL2NUM((unsigned long long)(uintptr_t)(ret)) : Qnil;
}

static VALUE cruby_zen_synth_pcm_release(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_pcm_release(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_pcm_frame_count(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_frame_count(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_pcm_channels(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_channels(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_pcm_sample_rate(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_sample_rate(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_pcm_has_loop(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_has_loop(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_pcm_loop_start(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_loop_start(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_pcm_loop_end(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_pcm_loop_end(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_create(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    int c_arg0 = NUM2INT(arg0);
    double c_arg1 = NUM2DBL(arg1);
    void* ret = (void*)(zen_synth_create(c_arg0, c_arg1));
    return (ret) ? ULL2NUM((unsigned long long)(uintptr_t)(ret)) : Qnil;
}

static VALUE cruby_zen_synth_destroy(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_destroy(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_reset(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_reset(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_play(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_play(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_stop(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_stop(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_pause(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_pause(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_resume(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_resume(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_is_playing(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_is_playing(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_set_volume(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    float c_arg1 = (float)NUM2DBL(arg1);
    zen_synth_set_volume(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_get_volume(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    float ret = zen_synth_get_volume(c_arg0);
    return DBL2NUM((double)(ret));
}

static VALUE cruby_zen_synth_set_gain(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    float c_arg1 = (float)NUM2DBL(arg1);
    zen_synth_set_gain(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_set_looping(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    zen_synth_set_looping(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_is_looping(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_is_looping(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_seek(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    zen_synth_seek(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_get_time(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double ret = zen_synth_get_time(c_arg0);
    return DBL2NUM(ret);
}

static VALUE cruby_zen_synth_get_duration(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double ret = zen_synth_get_duration(c_arg0);
    return DBL2NUM(ret);
}

static VALUE cruby_zen_synth_get_sample_rate(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_get_sample_rate(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_set_tempo_scale(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    zen_synth_set_tempo_scale(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_get_tempo_scale(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double ret = zen_synth_get_tempo_scale(c_arg0);
    return DBL2NUM(ret);
}

static VALUE cruby_zen_synth_set_transpose(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    zen_synth_set_transpose(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_get_transpose(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_get_transpose(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_set_track_mute(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    zen_synth_set_track_mute(c_arg0, c_arg1, c_arg2);
    return Qnil;
}

static VALUE cruby_zen_synth_get_track_mute(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    int ret = zen_synth_get_track_mute(c_arg0, c_arg1);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_set_track_volume(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    zen_synth_set_track_volume(c_arg0, c_arg1, c_arg2);
    return Qnil;
}

static VALUE cruby_zen_synth_get_track_volume(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float ret = zen_synth_get_track_volume(c_arg0, c_arg1);
    return DBL2NUM((double)(ret));
}

static VALUE cruby_zen_synth_clear_patches(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_clear_patches(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_stage_fm_header(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6, VALUE arg7, VALUE arg8, VALUE arg9, VALUE arg10) {
    (void)self;
    int c_arg0 = NUM2INT(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    int c_arg4 = NUM2INT(arg4);
    int c_arg5 = NUM2INT(arg5);
    int c_arg6 = NUM2INT(arg6);
    int c_arg7 = NUM2INT(arg7);
    int c_arg8 = NUM2INT(arg8);
    int c_arg9 = NUM2INT(arg9);
    int c_arg10 = NUM2INT(arg10);
    zen_synth_stage_fm_header(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6, c_arg7, c_arg8, c_arg9, c_arg10);
    return Qnil;
}

static VALUE cruby_zen_synth_stage_fm_op(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6, VALUE arg7, VALUE arg8, VALUE arg9, VALUE arg10, VALUE arg11) {
    (void)self;
    int c_arg0 = NUM2INT(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    int c_arg4 = NUM2INT(arg4);
    int c_arg5 = NUM2INT(arg5);
    int c_arg6 = NUM2INT(arg6);
    int c_arg7 = NUM2INT(arg7);
    int c_arg8 = NUM2INT(arg8);
    int c_arg9 = NUM2INT(arg9);
    int c_arg10 = NUM2INT(arg10);
    int c_arg11 = NUM2INT(arg11);
    zen_synth_stage_fm_op(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6, c_arg7, c_arg8, c_arg9, c_arg10, c_arg11);
    return Qnil;
}

static VALUE cruby_zen_synth_register_fm_patch(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_register_fm_patch(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_stage_psg_wave(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6, VALUE arg7) {
    (void)self;
    int c_arg0 = NUM2INT(arg0);
    float c_arg1 = (float)NUM2DBL(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    float c_arg5 = (float)NUM2DBL(arg5);
    float c_arg6 = (float)NUM2DBL(arg6);
    float c_arg7 = (float)NUM2DBL(arg7);
    zen_synth_stage_psg_wave(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6, c_arg7);
    return Qnil;
}

static VALUE cruby_zen_synth_stage_psg_env(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4) {
    (void)self;
    float c_arg0 = (float)NUM2DBL(arg0);
    float c_arg1 = (float)NUM2DBL(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    zen_synth_stage_psg_env(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4);
    return Qnil;
}

static VALUE cruby_zen_synth_stage_psg_mod(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5) {
    (void)self;
    float c_arg0 = (float)NUM2DBL(arg0);
    float c_arg1 = (float)NUM2DBL(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    float c_arg5 = (float)NUM2DBL(arg5);
    zen_synth_stage_psg_mod(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5);
    return Qnil;
}

static VALUE cruby_zen_synth_stage_psg_arp(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6, VALUE arg7, VALUE arg8) {
    (void)self;
    int c_arg0 = NUM2INT(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    int c_arg4 = NUM2INT(arg4);
    int c_arg5 = NUM2INT(arg5);
    int c_arg6 = NUM2INT(arg6);
    int c_arg7 = NUM2INT(arg7);
    int c_arg8 = NUM2INT(arg8);
    zen_synth_stage_psg_arp(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6, c_arg7, c_arg8);
    return Qnil;
}

static VALUE cruby_zen_synth_register_psg_patch(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_register_psg_patch(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_register_pcm_patch(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6, VALUE arg7, VALUE arg8, VALUE arg9, VALUE arg10, VALUE arg11) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    void* c_arg1 = NIL_P(arg1) ? NULL : (void*)(uintptr_t)NUM2ULL(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    int c_arg3 = NUM2INT(arg3);
    int c_arg4 = NUM2INT(arg4);
    int c_arg5 = NUM2INT(arg5);
    int c_arg6 = NUM2INT(arg6);
    float c_arg7 = (float)NUM2DBL(arg7);
    float c_arg8 = (float)NUM2DBL(arg8);
    int c_arg9 = NUM2INT(arg9);
    float c_arg10 = (float)NUM2DBL(arg10);
    float c_arg11 = (float)NUM2DBL(arg11);
    int ret = zen_synth_register_pcm_patch(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6, c_arg7, c_arg8, c_arg9, c_arg10, c_arg11);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_seq_clear(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_seq_clear(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_patch_event(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    int c_arg5 = NUM2INT(arg5);
    zen_synth_seq_add_patch_event(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_note_on(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5, VALUE arg6) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    float c_arg5 = (float)NUM2DBL(arg5);
    int c_arg6 = NUM2INT(arg6);
    zen_synth_seq_add_note_on(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5, c_arg6);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_note_off(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    zen_synth_seq_add_note_off(c_arg0, c_arg1, c_arg2);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_pitch(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    zen_synth_seq_add_pitch(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_pan(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    int c_arg4 = NUM2INT(arg4);
    zen_synth_seq_add_pan(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_add_fm_reg(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    int c_arg3 = NUM2INT(arg3);
    zen_synth_seq_add_fm_reg(c_arg0, c_arg1, c_arg2, c_arg3);
    return Qnil;
}

static VALUE cruby_zen_synth_seq_finalize(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    double c_arg1 = NUM2DBL(arg1);
    int c_arg2 = NUM2INT(arg2);
    double c_arg3 = NUM2DBL(arg3);
    double c_arg4 = NUM2DBL(arg4);
    zen_synth_seq_finalize(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4);
    return Qnil;
}

static VALUE cruby_zen_synth_set_channel_patch(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    int c_arg4 = NUM2INT(arg4);
    zen_synth_set_channel_patch(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4);
    return Qnil;
}

static VALUE cruby_zen_synth_note_on(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3, VALUE arg4, VALUE arg5) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    float c_arg4 = (float)NUM2DBL(arg4);
    int c_arg5 = NUM2INT(arg5);
    zen_synth_note_on(c_arg0, c_arg1, c_arg2, c_arg3, c_arg4, c_arg5);
    return Qnil;
}

static VALUE cruby_zen_synth_note_off(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    zen_synth_note_off(c_arg0, c_arg1);
    return Qnil;
}

static VALUE cruby_zen_synth_set_channel_pitch(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    float c_arg3 = (float)NUM2DBL(arg3);
    zen_synth_set_channel_pitch(c_arg0, c_arg1, c_arg2, c_arg3);
    return Qnil;
}

static VALUE cruby_zen_synth_set_channel_pan(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2, VALUE arg3) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    int c_arg3 = NUM2INT(arg3);
    zen_synth_set_channel_pan(c_arg0, c_arg1, c_arg2, c_arg3);
    return Qnil;
}

static VALUE cruby_zen_synth_write_fm_reg(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    int c_arg2 = NUM2INT(arg2);
    zen_synth_write_fm_reg(c_arg0, c_arg1, c_arg2);
    return Qnil;
}

static VALUE cruby_zen_synth_all_notes_off(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    zen_synth_all_notes_off(c_arg0);
    return Qnil;
}

static VALUE cruby_zen_synth_scope_size(VALUE self) {
    (void)self;
    int ret = zen_synth_scope_size();
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_scope_sample(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float ret = zen_synth_scope_sample(c_arg0, c_arg1);
    return DBL2NUM((double)(ret));
}

static VALUE cruby_zen_synth_render_to_sound(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    void* ret = (void*)(zen_synth_render_to_sound(c_arg0, c_arg1, c_arg2));
    return (ret) ? ULL2NUM((unsigned long long)(uintptr_t)(ret)) : Qnil;
}

static VALUE cruby_zen_synth_render_offline(VALUE self, VALUE arg0, VALUE arg1, VALUE arg2) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float c_arg2 = (float)NUM2DBL(arg2);
    int ret = zen_synth_render_offline(c_arg0, c_arg1, c_arg2);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_offline_sample_count(VALUE self, VALUE arg0) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int ret = zen_synth_offline_sample_count(c_arg0);
    return INT2NUM(ret);
}

static VALUE cruby_zen_synth_offline_sample(VALUE self, VALUE arg0, VALUE arg1) {
    (void)self;
    void* c_arg0 = NIL_P(arg0) ? NULL : (void*)(uintptr_t)NUM2ULL(arg0);
    int c_arg1 = NUM2INT(arg1);
    float ret = zen_synth_offline_sample(c_arg0, c_arg1);
    return DBL2NUM((double)(ret));
}

void Init_zenoo_synth(void) {
    VALUE rb_mZenoo = rb_define_module("Zenoo");
    VALUE rb_mNative = rb_define_module_under(rb_mZenoo, "Native");
    VALUE rb_mCoreC = rb_define_module_under(rb_mNative, "C");
    VALUE v_api = rb_funcall(rb_mCoreC, rb_intern("zen_audio_get_host_api"), 0);
    if (!NIL_P(v_api)) {
        zen_synth_set_host_api((const ZenAudioHostApi*)(uintptr_t)NUM2ULL(v_api));
    }

    VALUE rb_mSynthNative = rb_define_module_under(rb_mZenoo, "SynthNative");
    VALUE rb_mC = rb_define_module_under(rb_mSynthNative, "C");


    rb_define_singleton_method(rb_mC, "zen_ffi_synth_pcm_create_memory", cruby_zen_ffi_synth_pcm_create_memory, 4);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_load_file", cruby_zen_synth_pcm_load_file, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_release", cruby_zen_synth_pcm_release, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_frame_count", cruby_zen_synth_pcm_frame_count, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_channels", cruby_zen_synth_pcm_channels, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_sample_rate", cruby_zen_synth_pcm_sample_rate, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_has_loop", cruby_zen_synth_pcm_has_loop, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_loop_start", cruby_zen_synth_pcm_loop_start, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pcm_loop_end", cruby_zen_synth_pcm_loop_end, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_create", cruby_zen_synth_create, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_destroy", cruby_zen_synth_destroy, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_reset", cruby_zen_synth_reset, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_play", cruby_zen_synth_play, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_stop", cruby_zen_synth_stop, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_pause", cruby_zen_synth_pause, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_resume", cruby_zen_synth_resume, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_is_playing", cruby_zen_synth_is_playing, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_set_volume", cruby_zen_synth_set_volume, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_get_volume", cruby_zen_synth_get_volume, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_set_gain", cruby_zen_synth_set_gain, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_set_looping", cruby_zen_synth_set_looping, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_is_looping", cruby_zen_synth_is_looping, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_seek", cruby_zen_synth_seek, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_get_time", cruby_zen_synth_get_time, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_get_duration", cruby_zen_synth_get_duration, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_get_sample_rate", cruby_zen_synth_get_sample_rate, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_set_tempo_scale", cruby_zen_synth_set_tempo_scale, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_get_tempo_scale", cruby_zen_synth_get_tempo_scale, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_set_transpose", cruby_zen_synth_set_transpose, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_get_transpose", cruby_zen_synth_get_transpose, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_set_track_mute", cruby_zen_synth_set_track_mute, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_get_track_mute", cruby_zen_synth_get_track_mute, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_set_track_volume", cruby_zen_synth_set_track_volume, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_get_track_volume", cruby_zen_synth_get_track_volume, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_clear_patches", cruby_zen_synth_clear_patches, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_fm_header", cruby_zen_synth_stage_fm_header, 11);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_fm_op", cruby_zen_synth_stage_fm_op, 12);
    rb_define_singleton_method(rb_mC, "zen_synth_register_fm_patch", cruby_zen_synth_register_fm_patch, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_psg_wave", cruby_zen_synth_stage_psg_wave, 8);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_psg_env", cruby_zen_synth_stage_psg_env, 5);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_psg_mod", cruby_zen_synth_stage_psg_mod, 6);
    rb_define_singleton_method(rb_mC, "zen_synth_stage_psg_arp", cruby_zen_synth_stage_psg_arp, 9);
    rb_define_singleton_method(rb_mC, "zen_synth_register_psg_patch", cruby_zen_synth_register_psg_patch, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_register_pcm_patch", cruby_zen_synth_register_pcm_patch, 12);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_clear", cruby_zen_synth_seq_clear, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_patch_event", cruby_zen_synth_seq_add_patch_event, 6);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_note_on", cruby_zen_synth_seq_add_note_on, 7);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_note_off", cruby_zen_synth_seq_add_note_off, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_pitch", cruby_zen_synth_seq_add_pitch, 5);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_pan", cruby_zen_synth_seq_add_pan, 5);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_add_fm_reg", cruby_zen_synth_seq_add_fm_reg, 4);
    rb_define_singleton_method(rb_mC, "zen_synth_seq_finalize", cruby_zen_synth_seq_finalize, 5);
    rb_define_singleton_method(rb_mC, "zen_synth_set_channel_patch", cruby_zen_synth_set_channel_patch, 5);
    rb_define_singleton_method(rb_mC, "zen_synth_note_on", cruby_zen_synth_note_on, 6);
    rb_define_singleton_method(rb_mC, "zen_synth_note_off", cruby_zen_synth_note_off, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_set_channel_pitch", cruby_zen_synth_set_channel_pitch, 4);
    rb_define_singleton_method(rb_mC, "zen_synth_set_channel_pan", cruby_zen_synth_set_channel_pan, 4);
    rb_define_singleton_method(rb_mC, "zen_synth_write_fm_reg", cruby_zen_synth_write_fm_reg, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_all_notes_off", cruby_zen_synth_all_notes_off, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_scope_size", cruby_zen_synth_scope_size, 0);
    rb_define_singleton_method(rb_mC, "zen_synth_scope_sample", cruby_zen_synth_scope_sample, 2);
    rb_define_singleton_method(rb_mC, "zen_synth_render_to_sound", cruby_zen_synth_render_to_sound, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_render_offline", cruby_zen_synth_render_offline, 3);
    rb_define_singleton_method(rb_mC, "zen_synth_offline_sample_count", cruby_zen_synth_offline_sample_count, 1);
    rb_define_singleton_method(rb_mC, "zen_synth_offline_sample", cruby_zen_synth_offline_sample, 2);
}
