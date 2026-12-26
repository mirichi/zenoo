# frozen_string_literal: true

module Zenoo
  module Simple3D
    # 頂点レイアウト: pos3(0), normal3(1), uv2(2), color4(3) = 12 floats / vertex
    VERTEX_LAYOUT = "\x03\x03\x02\x04"
    VERTEX_DIVISORS = "\x00\x00\x00\x00"
    VERTEX_STRIDE = 12

    DEFAULT_3D_VERTEX = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec3 in_pos;
      layout (location = 1) in vec3 in_normal;
      layout (location = 2) in vec2 in_uv;
      layout (location = 3) in vec4 in_color;

      uniform mat4  u_model;
      uniform mat4  u_view_proj;
      uniform float u_flip_y;
      uniform vec4  u_tint_color;
      uniform vec4  u_uv_rect;

      out vec3 v_world_pos;
      out vec3 v_normal;
      out vec2 v_uv;
      out vec4 v_color;
      out float v_view_dist;

      void main() {
          vec4 world_pos = u_model * vec4(in_pos, 1.0);
          v_world_pos = world_pos.xyz;

          // 非均一スケールに対応するための 3x3 余因子行列による法線変換
          mat3 m3 = mat3(u_model);
          vec3 c0 = cross(m3[1], m3[2]);
          vec3 c1 = cross(m3[2], m3[0]);
          vec3 c2 = cross(m3[0], m3[1]);
          vec3 wn = mat3(c0, c1, c2) * in_normal;
          float nlen = length(wn);
          v_normal = (nlen > 0.00001) ? (wn / nlen) : vec3(0.0, 1.0, 0.0);

          vec4 clip = u_view_proj * world_pos;
          v_view_dist = max(clip.w, 0.0);

          // Zenoo の u_flip_y: 画面描画時は -1.0 (そのまま)、FBO 描画時は +1.0 (Y反転して書き込み正立表示)
          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          clip.y = clip.y * -flip;
          gl_Position = clip;

          v_uv = u_uv_rect.xy + in_uv * u_uv_rect.zw;
          v_color = in_color * u_tint_color;
      }
    GLSL

    DEFAULT_3D_FRAGMENT = <<~'GLSL'
      #version 330 core
      in vec3 v_world_pos;
      in vec3 v_normal;
      in vec2 v_uv;
      in vec4 v_color;
      in float v_view_dist;

      uniform sampler2D u_texture;
      uniform vec3  u_light_dir;
      uniform vec3  u_light_color;
      uniform vec3  u_ambient_color;
      uniform vec3  u_fog_color;
      uniform vec4  u_fog_params; // near, far, enabled(0/1), unused
      uniform float u_unlit;
      uniform float u_alpha_cutoff;

      out vec4 fragColor;

      void main() {
          vec4 base = v_color * texture(u_texture, v_uv);
          if (u_alpha_cutoff > 0.0 && base.a < u_alpha_cutoff) discard;
          vec3 rgb = base.rgb;

          if (u_unlit < 0.5) {
              vec3 n = normalize(v_normal);
              vec3 l = normalize(-u_light_dir);
              float ndl = max(dot(n, l), 0.0);
              vec3 lit = u_ambient_color + u_light_color * ndl;
              rgb *= lit;
          }

          if (u_fog_params.z > 0.5) {
              float span = max(u_fog_params.y - u_fog_params.x, 0.0001);
              float f = clamp((v_view_dist - u_fog_params.x) / span, 0.0, 1.0);
              rgb = mix(rgb, u_fog_color, f);
          }

          fragColor = vec4(rgb, base.a);
      }
    GLSL

    @default_shader = nil
    @pipeline = nil

    def self.default_shader
      @default_shader ||= Shader.new(DEFAULT_3D_VERTEX, DEFAULT_3D_FRAGMENT)
    end

    def self.pipeline
      @pipeline ||= Backend::Pipeline.new(
        Backend::Topology::TRIANGLES,
        VERTEX_LAYOUT,
        VERTEX_DIVISORS,
        0
      )
    end

    def self.__release_shader
      sh = @default_shader
      @default_shader = nil
      sh.__release_native if sh
    end
  end
end

Zenoo::Window.__register_native_shutdown_hook(
  -> { Zenoo::Simple3D.__release_shader }
)
