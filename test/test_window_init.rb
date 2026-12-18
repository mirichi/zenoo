# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

ROOT_DIR = File.expand_path("..", __dir__)
LIB_DIR  = File.join(ROOT_DIR, "lib")
RUBY_BIN = RbConfig.ruby

passed = 0
failed = 0

check = lambda do |cond, msg|
  if cond
    passed += 1
  else
    failed += 1
    warn "[FAIL] WindowInit: #{msg}"
  end
end

run_snippet = lambda do |code, chdir: ROOT_DIR, env: {}|
  full_env = { "ZENOO_TEST_FRAMES" => "3" }.merge(env)
  out, err, status = Open3.capture3(full_env, RUBY_BIN, "-I#{LIB_DIR}", "-e", code, chdir: chdir)
  [status.success?, out, err]
end

# 1. 別ディレクトリからの require 'zenoo' で即時フォント読込クラッシュしないこと
ok, out, err = run_snippet.call(<<~'RUBY', chdir: Dir.tmpdir)
  require "zenoo"
  sinclair_iv = Zenoo::Font.instance_variable_get(:@sinclair_font)
  mplus_iv = Zenoo::Font.instance_variable_get(:@mplus_font)
  puts [Window.width, Window.height, sinclair_iv.nil?, mplus_iv.nil?].join(",")
RUBY
last_line = out.lines.last&.strip
check.call(ok && last_line == "1280,720,true,true", "require 'zenoo' from tmpdir succeeds without eager font load (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 2. Window.loop 前の設定保持と反映 (width, height, title, scale, scale_mode, vsync, target_fps, cursor_visible, cursor, window_position)
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  Window.width = 800
  Window.height = 600
  Window.title = "PreTitle"
  Window.scale = 1.5
  Window.scale_mode = :integer
  Window.vsync = true
  Window.target_fps = 30
  Window.cursor_visible = false
  Window.cursor = :crosshair
  Window.window_position = [120, 140]

  pre_vals = [
    Window.width, Window.height, Window.title, Window.scale,
    Window.scale_mode, Window.vsync, Window.target_fps,
    Window.cursor_visible, Window.cursor, Window.window_position
  ]
  puts "PRE=#{pre_vals.inspect}"

  checked = false
  Window.loop do
    unless checked
      checked = true
      in_vals = [
        Window.width, Window.height, Window.title,
        Window.scale_mode, Window.vsync, Window.target_fps,
        Window.cursor_visible, Window.cursor
      ]
      puts "IN=#{in_vals.inspect}"
    end
  end
RUBY
expected_pre = 'PRE=[800, 600, "PreTitle", 1.5, :integer, true, 30, false, :crosshair, [120, 140]]'
expected_in  = 'IN=[800, 600, "PreTitle", :integer, true, 30, false, :crosshair]'
check.call(ok && out.include?(expected_pre) && out.include?(expected_in),
           "Pre-loop settings preserved and applied (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 3. Window.loop 前の Window.window_size= 保持と反映
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  Window.window_size = [720, 480]
  pre_ws = Window.window_size
  in_ws = nil
  Window.loop do
    in_ws ||= Window.window_size
  end
  puts "PRE_WS=#{pre_ws.inspect};IN_WS=#{in_ws.inspect}"
RUBY
check.call(ok && out.include?("PRE_WS=[720, 480];IN_WS=[720, 480]"),
           "Pre-loop Window.window_size= preserved and applied (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 4. Window.width=/height=/title= 後に Image.new (zen_ensure_context) を呼んでも設定が壊れないこと
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  Window.width = 800
  Window.height = 600
  Window.title = "KeepMe"
  img = Image.new(16, 16)
  after_img = [Window.width, Window.height, Window.title, img.width, img.height]
  in_loop = nil
  Window.loop do
    in_loop ||= [Window.width, Window.height, Window.title]
    Window.draw(10, 10, img)
  end
  puts "AFTER_IMG=#{after_img.inspect};IN_LOOP=#{in_loop.inspect}"
RUBY
check.call(ok && out.include?('AFTER_IMG=[800, 600, "KeepMe", 16, 16];IN_LOOP=[800, 600, "KeepMe"]'),
           "zen_ensure_context preserves pre-configured logical size and title (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 5. GameScene のデフォルトカメラ中心が Window.loop(800, 600) に追従し、camera=nil も維持されること
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  require "zenoo/ext/scene"

  class DummyPlayScene < GameScene
  end

  scene = DummyPlayScene.new
  nil_scene = DummyPlayScene.new
  nil_scene.camera = nil

  Scene.change(scene)
  cam_coords = nil
  Window.loop(800, 600) do
    Scene.call
    cam_coords ||= [scene.camera.x, scene.camera.y, nil_scene.camera.nil?]
  end
  puts "CAM=#{cam_coords.inspect}"
RUBY
check.call(ok && out.include?("CAM=[400.0, 300.0, true]"),
           "GameScene camera lazily initializes to (400.0, 300.0) and respects explicit nil (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 6. Image.new 先行 + Window.loop(..., msaa: 4) の組み合わせが正常完了すること
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  img = Image.new(32, 32)
  frames = 0
  Window.loop(640, 480, "PreImageMSAA", msaa: 4) do
    frames += 1
    Window.clear([20, 30, 40, 255])
    Window.draw(320, 240, img)
    Window.draw_circle(320, 240, 40, color: :cyan)
  end
  puts "FRAMES=#{frames};MSAA=#{Window.msaa}"
RUBY
check.call(ok && out.include?("FRAMES=3;"),
           "Image.new before Window.loop(msaa: 4) completes 3 frames cleanly (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

# 7. ネイティブ環境での 2 回連続 Window.loop において、GPU キャッシュ・フォントアトラスが破綻しないこと
ok, out, err = run_snippet.call(<<~'RUBY')
  require "zenoo"
  require "zenoo/ext/particle"

  def snap(str, size)
    img = Image.new(96, 48)
    Image.render_to(img) do
      Window.clear(:clear)
      Window.draw_text(0, 0, str, size: size, color: :white)
    end
    bits = []
    48.times do |y|
      96.times do |x|
        bits << (img.get_pixel(x, y).to_a[3] > 0 ? 1 : 0)
      end
    end
    bits
  end

  w24 = []
  w48 = []
  rects = []

  2.times do |n|
    done = false
    Window.loop(320, 240, "DoubleLoop #{n}") do
      unless done
        done = true
        if n == 1
          snap("MMM", 24)
          snap("MMM", 48)
        end
        w24 << snap("WWW", 24)
        w48 << snap("WWW", 48)
        r_img = Image.new(16, 16)
        Image.render_to(r_img) { Window.draw_rect(0, 0, 16, 16, color: :blue) }
        rects << r_img.get_pixel(8, 8).to_a
        ParticleEmitter.default_shader
      end
    end
    GC.start
  end

  w24_same = (w24[0] == w24[1]) && w24[0].sum > 0
  w48_same = (w48[0] == w48[1]) && w48[0].sum > 0
  rect_ok = (rects[0] == rects[1]) && (rects[1] == [0, 0, 255, 255])
  puts "DL=#{w24_same},#{w48_same},#{rect_ok}"
RUBY
last_line = out.include?("DL=true,true,true")
check.call(ok && last_line,
           "Second Window.loop rebuilds font atlas and GPU shader caches cleanly (ok=#{ok}, out=#{out.inspect}, err=#{err.inspect})")

puts "[WindowInit] passed=#{passed}, failed=#{failed}"
exit(1) if failed > 0
