# frozen_string_literal: true

module Zenoo
  # カスタム GLSL シェーダー管理クラス
  class Shader
    # ユーザー向け Shader コンストラクタ
    # - 1引数: Fragment Shader 単体指定（DEFAULT_SPRITE_VERTEX を自動補完）
    # - 2引数: Vertex Shader, Fragment Shader を両方指定
    #
    # - `vert_or_frag` (`String`): Vertex Shader ソース（第2引数省略時は Fragment Shader ソース）
    # - `frag` (`String`, `nil`): Fragment Shader ソース
    def initialize(vert_or_frag, frag = nil)
      if frag.nil?
        vert = Shaders::DEFAULT_SPRITE_VERTEX
        frag_s = vert_or_frag
      else
        vert = vert_or_frag
        frag_s = frag
      end
      ptr = Native::C.zen_ffi_shader_create(vert ? vert.to_s : "", frag_s ? frag_s.to_s : "")
      unless ptr
        err = Native::C.zen_shader_get_last_error
        msg = (err && !err.empty?) ? "Failed to compile shader: #{err}" : "Failed to compile shader"
        raise RuntimeError, msg
      end

      @ptr = ptr
      @box = [ptr]
      Native.install_finalizer(self, @box, Native::KIND_SHADER)
    end

    # 内部用: GL コンテキスト破棄前にシェーダーを即時解放する（以後ファイナライザは何もしない）
    # @api private
    def __release_native
      p = @box[0]
      return unless p
      @box[0] = nil
      @ptr = nil
      Native::C.zen_ffi_destroy_handle(p, Native::KIND_SHADER)
    end
  end
end
