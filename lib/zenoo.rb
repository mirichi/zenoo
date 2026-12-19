# ====================================================
# Zenoo バインダのロード
# ====================================================
if RUBY_ENGINE == "spinel"
  # Spinel AOT 環境 (FFI 宣言)
  require_relative '../ext/spinel/zenoo_ffi'
else
  # CRuby C拡張 (.so) 環境
  begin
    send(:require_relative, '../ext/zenoo/zenoo')
  rescue LoadError
    # ロードできなかった場合は呼び出し側で処理
  end
end

if RUBY_ENGINE != "spinel"
  $LOAD_PATH.unshift(__dir__) unless $LOAD_PATH.include?(__dir__)
end

require_relative 'zenoo/native'

# ==========================================
# 共通 Ruby レイヤー (CRuby / Spinel 完全共通)
# ==========================================
require_relative 'zenoo/color'
require_relative 'zenoo/backend'
require_relative 'zenoo/font'
require_relative 'zenoo/shaders/default_shaders'
require_relative 'zenoo/shaders/sdf_card_shader'
require_relative 'zenoo/shaders/sdf_font_shader'
require_relative 'zenoo/shader'
require_relative 'zenoo/image'
require_relative 'zenoo/input'
require_relative 'zenoo/browser'
require_relative 'zenoo/window'
require_relative 'zenoo/sound'
require_relative 'zenoo/collision'
require_relative 'zenoo/sprite'
require_relative 'zenoo/camera'
require_relative 'zenoo/vertex_buffer'
require_relative 'zenoo/mesh'

# トップレベルへの便利エイリアス (DXRubyスタイル・コア分のみ)
# ※ 拡張クラス・モジュール (Canvas, SoundEffect, Easing, Tween, Tweenable, Tilemap, UI, Bone, SkinnedMesh, ParticleEmitter, ParticleSystem, InstanceBuffer, VirtualPad, Scene, GameScene, Profiler, Physics, PhysicsSprite, Synth, Ribbon 等) は
#   各 `zenoo/ext/<module>` を require した際にトップレベルへ定義されます。
# ※ 低レベル頂点バッファ `Zenoo::VertexBuffer` は内部・拡張実装用インフラとして `Zenoo` 名前空間下のみに定義されます。
Window         = Zenoo::Window
Browser        = Zenoo::Browser
Input          = Zenoo::Input
Image          = Zenoo::Image
Mesh           = Zenoo::Mesh
Shader         = Zenoo::Shader
Color          = Zenoo::Color
Font           = Zenoo::Font
Audio          = Zenoo::Audio
Sound          = Zenoo::Sound
Collision      = Zenoo::Collision
Camera         = Zenoo::Camera
Sprite         = Zenoo::Sprite

# ====================================================
# CRuby 専用 開発支援モジュール (Spinel 静的走査回避)
# ====================================================
if RUBY_ENGINE != "spinel"
  begin
    send(:require_relative, 'zenoo/ext/dev')
  rescue LoadError
    # ロードできなかった場合は無視
  end
end



