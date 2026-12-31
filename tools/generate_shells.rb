#!/usr/bin/env ruby
# frozen_string_literal: true

# Zenoo Shell Generator
# examples/web/shell_template.html を元に、全デモ用の shell_*.html を一括生成します。
# アスペクト比固定を全廃し、全画面制御やスタイルを完全統一します。

BASE_DIR = File.expand_path("..", __dir__)
TEMPLATE_PATH = File.join(BASE_DIR, "examples", "web", "shell_template.html")
WEB_DIR = File.join(BASE_DIR, "examples", "web")
DOCS_DIR = (ENV["DOCS_DIR"] && !ENV["DOCS_DIR"].empty?) ? ENV["DOCS_DIR"] : File.join(File.dirname(BASE_DIR), "zenoo-pages", "examples")

DOCS_MAP = {
  "shell.html" => "vector",
  "shell_articulated.html" => "articulated",
  "shell_atlas.html" => "atlas",
  "shell_billiards.html" => "billiards",
  "shell_canvas_mesh.html" => "canvas_mesh",
  "shell_clip.html" => "clip",
  "shell_collision.html" => "collision",
  "shell_coords.html" => "coords",
  "shell_danmaku.html" => "danmaku",
  "shell_font.html" => "font",
  "shell_game.html" => "game",
  "shell_gui.html" => "gui",
  "shell_image.html" => "image",
  "shell_jelly_slice.html" => "jelly_slice",
  "shell_mesh_deform.html" => "mesh_deform",
  "shell_neon_abyss.html" => "neon_abyss",
  "shell_particle_editor.html" => "particle_editor",
  "shell_particles.html" => "particles",
  "shell_procedural_runner.html" => "procedural_runner",
  "shell_rally_drift.html" => "rally_drift",
  "shell_scene.html" => "scene",
  "shell_skinned_mesh.html" => "skinned_mesh",
  "shell_sound.html" => "sound",
  "shell_sound_generator.html" => "sound_generator",
  "shell_sprite_animation.html" => "sprite_animation",
  "shell_strato_vanguard.html" => "strato_vanguard",
  "shell_suncoast_run.html" => "suncoast_run",
  "shell_tween.html" => "tween",
  "shell_wire_rush.html" => "wire_rush",
  "shell_zero_gravity.html" => "zero_gravity"
}.freeze

DEMOS = {
  "shell.html" => {
    title: "Zenoo Vector Graphics Showcase (Spinel Wasm)",
    heading: "ZENOO VECTOR GRAPHICS SHOWCASE",
    desc: "HTML5 Canvas 2D Style API &amp; Shader Gradients | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_vector_graphics.rb",
    menu: false
  },
  "shell_articulated.html" => {
    title: "Zenoo 2D Articulated Sprite &amp; Hierarchical Collision (Spinel Wasm)",
    heading: "Zenoo 2D Articulated Sprite &amp; Hierarchy",
    desc: "Pure Ruby + WebGL 2.0 (Spinel AOT) | 2Dボーン・親子階層コライダー同期",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_articulated_sprite.rb",
    menu: false
  },
  "shell_atlas.html" => {
    title: "Zenoo Texture Atlas Showcase (Spinel Wasm)",
    heading: "ZENOO TEXTURE ATLAS &amp; SUB-IMAGE SHOWCASE",
    desc: "Image#sub_image &amp; Auto-Batching (1 Draw Call) | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_texture_atlas.rb",
    menu: false
  },
  "shell_billiards.html" => {
    title: "Zenoo Billiards & 3D Rolling Shader (Spinel Wasm)",
    heading: "ZENOO BILLIARDS &amp; 3D ROLLING SHADER",
    desc: "MTV (Penetration) 2D 剛体物理 + 3D クオータニオン転がりシェーダー",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_billiards.rb",
    menu: false
  },
  "shell_canvas_mesh.html" => {
    title: "Zenoo Canvas to Mesh &amp; Vector Sprites (Spinel Wasm)",
    heading: "Zenoo Canvas to Mesh &amp; Vector Sprites",
    desc: "Pure Ruby + WebGL 2.0 (Spinel AOT) | Canvas 描画の VBO メッシュ化・1ドローコール大量バッチ描画",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_canvas_mesh.rb",
    menu: false
  },
  "shell_clip.html" => {
    title: "Zenoo Hardware Clipping Showcase (Spinel Wasm)",
    heading: "ZENOO HARDWARE CLIPPING SHOWCASE",
    desc: "Window.clip (local: false vs local: true) | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_window_clip.rb",
    menu: false
  },
  "shell_collision.html" => {
    title: "Zenoo GJK Collision Playground (Spinel Wasm)",
    heading: "ZENOO GJK COLLISION PLAYGROUND",
    desc: "Pure Ruby GJK Algorithm × Spinel AOT Transpiler × WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_collision.rb",
    menu: false
  },
  "shell_coords.html" => {
    title: "Zenoo Sprite &amp; Collision Coords Visualizer (Spinel Wasm)",
    heading: "ZENOO SPRITE &amp; COLLISION COORDS VISUALIZER",
    desc: "Anchor / Pivot / Offset / Position 実機シミュレーター",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_sprite_coords.rb",
    menu: false
  },
  "shell_danmaku.html" => {
    title: "Zenoo GPU Danmaku Storm (Spinel Wasm)",
    heading: "Zenoo: GPU Danmaku Storm (75,000 Bullets)",
    desc: "WebGL 2.0 GPU Instancing &bull; Annular Sector Collision Detection &bull; Spinel AOT Wasm",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_gpu_danmaku.rb",
    menu: false
  },
  "shell_font.html" => {
    title: "Zenoo SDF Text &amp; Font Showcase (Spinel Wasm)",
    heading: "ZENOO SDF TEXT &amp; FONT SHOWCASE",
    desc: "SDF Dynamic Atlas &amp; High Quality Typography | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_ttf_sdf_font.rb",
    menu: false
  },
  "shell_game.html" => {
    title: "Zenoo Survival Shooting (Spinel Wasm)",
    heading: "ZENOO SURVIVAL SHOOTING",
    desc: "Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_zenoo.rb",
    menu: true
  },
  "shell_gui.html" => {
    title: "Zenoo Retained-Mode GUI Showcase (Spinel Wasm)",
    heading: "ZENOO RETAINED-MODE GUI &amp; RESIZABLE WINDOW",
    desc: "Pure Ruby Sprite-based Retained Mode UI System | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_gui_widgets.rb",
    menu: false
  },
  "shell_procedural_runner.html" => {
    title: "Zenoo Procedural Runner & Sword IK (Spinel Wasm)",
    heading: "ZENOO PROCEDURAL RUNNER &amp; SWORD IK",
    desc: "走る脚の楕円接地IK・凝った腰の4大挙動 &amp; 肩子Sprite腕IK剣撃デモ | Powered by Spinel AOT",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_procedural_runner.rb",
    menu: false
  },
  "shell_rally_drift.html" => {
    title: "RALLY DRIFT — Top-Down Counter-Steer Rally Championship (Spinel Wasm)",
    heading: "RALLY DRIFT — TOP-DOWN COUNTER-STEER RALLY CHAMPIONSHIP",
    desc: "3車種(MILD/RALLY/WILD) × 全5コース(周回3＋A-to-B峠・多路面SS2) | CHAMPIONSHIP / FREE RUN・ペースノート・操作色分けゴーストライン・デルタタイム・自動保存＆削除 | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_rally_drift.rb",
    menu: false
  },
  "shell_image.html" => {
    title: "Zenoo Sprite & Blend Modes Showcase (Spinel Wasm)",
    heading: "Zenoo: Sprite &amp; Blend Modes Showcase",
    desc: "Rotation / Scale / Flip / Pivot / offset_mode / Alpha / :alpha, :add, :multiply Blend",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_draw_image.rb",
    menu: false
  },
  "shell_jelly_slice.html" => {
    title: "Jelly Slice — Soft-Body Puzzle (Spinel Wasm)",
    heading: "JELLY SLICE — SOFT-BODY PUZZLE",
    desc: "Pure Ruby XPBD 軟体物理 × 動的 Zenoo::Mesh 変形 × ラインスライス分裂 | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_jelly_slice.rb",
    menu: false
  },
  "shell_wire_rush.html" => {
    title: "WIRE RUSH — One-Finger Wire Action (Spinel Wasm)",
    heading: "WIRE RUSH — ONE-FINGER WIRE ACTION",
    desc: "長押しでワイヤー、離して壁をぶち破れ | FBO Bloom＆空間歪み × GPU Instancing 4096破片 × Bone IK × YM2151 FM BGM | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_wire_rush.rb",
    menu: false
  },
  "shell_mesh_deform.html" => {
    title: "Zenoo 2D Mesh Deformation &amp; 2-Stream Instancing (Spinel Wasm)",
    heading: "Zenoo 2D Mesh Deformation &amp; 2-Stream Instancing",
    desc: "Pure Ruby + WebGL 2.0 (Spinel AOT) | 2ストリームVBO &amp; Mesh変形API",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_mesh_deform.rb",
    menu: false
  },
  "shell_neon_abyss.html" => {
    title: "NEON ABYSS — Luminous Leviathan &amp; 2D GI (Spinel Wasm)",
    heading: "NEON ABYSS: Luminous Leviathan &amp; 2D Global Illumination",
    desc: "Multi-Pass FBO, 12-Light 2D Raymarching GI, 10,000 GPU Particles, FABRIK IK &amp; Mirror Water | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_neon_abyss.rb",
    menu: false
  },
  "shell_particle_editor.html" => {
    title: "Zenoo 2D GPU Particle Designer & Editor (Spinel Wasm)",
    heading: "ZENOO GPU PARTICLE DESIGNER &amp; EDITOR",
    desc: "InstanceBuffer + GPU解析シェーダー マルチレイヤーパーティクルエディタ | Powered by Spinel AOT",
    src: "https://github.com/mirichi/zenoo/blob/master/tools/particle_editor.rb",
    menu: false
  },
  "shell_particles.html" => {
    title: "Zenoo GPU Particle Storm (Spinel Wasm)",
    heading: "Zenoo: GPU Particle Storm",
    desc: "WebGL 2.0 GPU Instancing &bull; 100,000+ Particles &bull; Spinel AOT Wasm",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/gpu_particles.rb",
    menu: false
  },
  "shell_scene.html" => {
    title: "Zenoo Scene & Transition Demo (Spinel Wasm)",
    heading: "ZENOO SCENE &amp; TRANSITION DEMO",
    desc: "Stack-based Scenes, Transitions, Below Freeze/Live | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_scene.rb",
    menu: false
  },
  "shell_skinned_mesh.html" => {
    title: "Zenoo 2D SkinnedMesh &amp; Bone Demo (Spinel Wasm)",
    heading: "Zenoo 2D SkinnedMesh &amp; Bone",
    desc: "Pure Ruby + WebGL 2.0 (Spinel AOT) | 頂点シェーダースキニング &amp; 重みマップ (Weight Map)",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_skinned_mesh.rb",
    menu: false
  },
  "shell_sound.html" => {
    title: "Zenoo Audio & Sound Demo (Spinel Wasm)",
    heading: "Zenoo Audio & Sound Engine",
    desc: "miniaudio + stb_vorbis + SoundEffect (PCM Synthesis) on WebAssembly",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_sound.rb",
    menu: false
  },
  "shell_sound_generator.html" => {
    title: "Zenoo Retro SE Synthesizer & Generator (Spinel Wasm)",
    heading: "ZENOO RETRO SOUND EFFECT GENERATOR",
    desc: "8-bit / Arcade Sound Synthesizer &amp; Real-time Waveform Scope | Powered by Spinel AOT",
    src: "https://github.com/mirichi/zenoo/blob/master/tools/sound_generator.rb",
    menu: false
  },
  "shell_sprite_animation.html" => {
    title: "Zenoo Diagonal Animated Sprite &amp; Multi-Layer Tilemap (Spinel Wasm)",
    heading: "ZENOO DIAGONAL SPRITE &amp; MULTI-LAYER TILEMAP",
    desc: "斜め4方向スプライト (右下/右上) &amp; 行単位多層YソートTilemap | Powered by Spinel AOT",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_sprite_animation.rb",
    menu: false
  },
  "shell_strato_vanguard.html" => {
    title: "STRATO VANGUARD — High-Speed 3D Surface Rail Shooter (Spinel Wasm)",
    heading: "STRATO VANGUARD — HIGH-SPEED 3D SURFACE RAIL SHOOTER",
    desc: "Simple3D × Custom GLSL Shaders × Rolling Horizon × Multi-Lock Missiles × YM2151 FM Synth | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_strato_vanguard.rb",
    menu: false
  },
  "shell_suncoast_run.html" => {
    title: "SUNCOAST RUN — Coastal Highway Racer (Spinel Wasm)",
    heading: "SUNCOAST RUN — COASTAL HIGHWAY RACER",
    desc: "Classic Open-Top Pseudo-3D Arcade Racer &bull; GLSL Shaders &amp; YM2151 FM Synth | Powered by Spinel AOT &amp; WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/game_suncoast_run.rb",
    menu: false
  },
  "shell_tween.html" => {
    title: "Zenoo Tween & Easing Animation (Spinel Wasm)",
    heading: "ZENOO TWEEN &amp; EASING ANIMATION",
    desc: "Fluid Method Chaining &amp; Event Triggering × Spinel AOT Transpiler × WebGL 2.0",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_tween.rb",
    menu: false
  },
  "shell_zero_gravity.html" => {
    title: "Zenoo Zero-Gravity Immediate-Mode Physics (Spinel Wasm)",
    heading: "ZENOO ZERO-GRAVITY 2D RIGID BODY PHYSICS",
    desc: "無重力 2D 剛体物理シミュレーション (多角形・楕円・OBB・カプセル)",
    src: "https://github.com/mirichi/zenoo/blob/master/examples/demo_zero_gravity.rb",
    menu: false
  }
}.freeze

MENU_BUTTON_HTML = '<button class="btn btn-menu" id="btn-menu">MENU (右クリック/ESC)</button>'

def generate_targets(targets = nil)
  unless File.exist?(TEMPLATE_PATH)
    warn "Error: Template not found at #{TEMPLATE_PATH}"
    exit 1
  end

  template = File.read(TEMPLATE_PATH, encoding: "UTF-8").gsub("\r\n", "\n")

  # 指定された対象のみに絞り込み (未指定なら全件)
  # 引数は "shell_procedural_runner.html", "shell_procedural_runner", "procedural_runner" いずれの形式でも受け付ける
  items = []
  if targets && !targets.empty?
    target_keys = {}
    targets.each do |t|
      name = t.strip
      name = "#{name}.html" unless name.end_with?(".html")
      name = "shell_#{name}" if !name.start_with?("shell_") && name != "shell.html"
      target_keys[name] = true
    end

    DEMOS.each do |filename, meta|
      items << [filename, meta] if target_keys.key?(filename)
    end
    if items.empty?
      warn "Warning: No matching demos found for targets: #{targets.inspect}"
      return
    end
  else
    items = DEMOS.to_a
  end

  count = 0
  skipped = 0
  items.each do |filename, meta|
    out_path = File.join(WEB_DIR, filename)
    extra_btn = meta[:menu] ? MENU_BUTTON_HTML : ""

    content = template
      .gsub("{{TITLE}}") { meta[:title] }
      .gsub("{{HEADING}}") { meta[:heading] }
      .gsub("{{DESCRIPTION}}") { meta[:desc] }
      .gsub("{{SOURCE_URL}}") { meta[:src] }
      .gsub("{{EXTRA_BUTTONS}}") { extra_btn }

    # 改行コードの差異や内容に変更がない場合は上書き書き込みせずスキップ (git dirty防止)
    need_write_web = true
    if File.exist?(out_path)
      existing = File.read(out_path, encoding: "UTF-8").gsub("\r\n", "\n")
      if existing == content
        need_write_web = false
        skipped += 1
      end
    end

    if need_write_web
      File.write(out_path, content, mode: "wb:UTF-8")
      count += 1
    end

    # docs/<dir>/index.html が既に存在する場合、Wasm再ビルド不要でシェルHTMLのみ即座に同期
    dir_name = DOCS_MAP[filename]
    if dir_name
      docs_target = File.join(DOCS_DIR, dir_name, "index.html")
      if File.exist?(docs_target)
        docs_content = content.gsub("{{{ SCRIPT }}}") { '<script async type="text/javascript" src="index.js"></script>' }
        existing_docs = File.read(docs_target, encoding: "UTF-8").gsub("\r\n", "\n")
        if existing_docs != docs_content
          File.write(docs_target, docs_content, mode: "wb:UTF-8")
        end
      end
    end
  end

  if targets && !targets.empty?
    puts "Successfully generated #{count} shell HTML files (targets: #{targets.join(', ')})!"
  else
    puts "Successfully updated #{count} shell HTML files (#{skipped} unchanged files skipped)!"
  end
end

if __FILE__ == $0
  if ARGV.empty?
    generate_targets(nil)
  else
    generate_targets(ARGV)
  end
end
