# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "zenoo"
TOPLEVEL_VERTEX_BUFFER_HIDDEN = !Object.const_defined?(:VertexBuffer)
require "zenoo/ext/animator"
require "zenoo/ext/canvas"
require "zenoo/ext/mesh_shapes"
require "zenoo/ext/ribbon"
require "zenoo/ext/sound_effect"
require "zenoo/ext/tilemap"
require "zenoo/ext/ui"
require "zenoo/ext/bone"
require "zenoo/ext/skinned_mesh"
require "zenoo/ext/particle"
require "zenoo/ext/instance_buffer"
require "zenoo/ext/scene"

include Zenoo

ENV["ZENOO_TEST_FRAMES"] ||= "3"

passed = 0
failed = 0

check = lambda do |cond, msg|
  if cond
    passed += 1
  else
    failed += 1
    warn "[FAIL] GFX Test: #{msg}"
  end
end

initialized = false
frame = 0

cv = nil
non_sq_mesh = nil
emitter = nil
t_img = nil
tall_img = nil
tm = nil
custom_cam = nil
drawn_tall_ys = []
orig_win_draw = nil
checked_draw_row_y = false
ui_stage = nil
persistent_cam = nil
reset_fbo = nil

at_exit do
  Window.define_singleton_method(:draw, orig_win_draw) if orig_win_draw
  unless checked_draw_row_y
    check.call(false, "Tilemap draw_row_extras never executed check")
  end
  check.call(frame >= 1, "Window.loop executed at least 1 frame (frame=#{frame})")
  puts "[GFX Bugs] passed=#{passed}, failed=#{failed}"
  exit!(1) if failed > 0
end

Window.loop(640, 480, "Zenoo GFX Bug Verification") do
  frame += 1

  if frame == 2
    check.call(Window.camera.equal?(persistent_cam), "Frame boundary restores persistent Window.camera after nested block exception")
    check.call(Window.active_camera.equal?(persistent_cam), "Frame boundary resets Window.without_camera depth and restores active_camera")
    check.call(Window.__offset_x == 0.0 && Window.__offset_y == 0.0, "Frame boundary resets Window offset_x/offset_y after clip/render_to exception")
    check.call(Window.current_clip.nil?, "Frame boundary clears Backend clip stack after Window.clip exception")
    check.call(Backend.current_target.nil?, "Frame boundary clears Backend target stack after Image.render_to exception")
    check.call(Window.canvas.line_width == 1.0, "Frame boundary resets shared Window.canvas line_width after draw_path exception")
    cv_stack = Window.canvas.instance_variable_get(:@state_stack)
    cv_tf = Window.canvas.instance_variable_get(:@transform)
    check.call(cv_stack.empty? && cv_tf.e == 0.0 && cv_tf.f == 0.0, "Frame boundary clears Window.canvas state_stack and transform after draw_path exception")
    Window.camera = nil
  elsif frame == 3
    check.call(Window.camera.equal?(persistent_cam) && Window.active_camera.equal?(persistent_cam), "Normal frame boundary preserves persistent Window.camera")
    Window.camera = nil
  end

  unless initialized
    initialized = true

    # 1. Mesh.grid (width, height, cols:, rows:) + set_offset 3-arg + API cleanups (get_point, reset!, no [], no reset_deform!)
    grid = Mesh.grid(200, 100, cols: 8, rows: 4)
    check.call(grid.width == 200.0 && grid.height == 100.0 && grid.cols == 8 && grid.rows == 4, "Mesh.grid respects 200x100 and cols=8, rows=4 (got #{grid.width}x#{grid.height}, #{grid.cols}x#{grid.rows})")
    grid.set_offset(0, 12.0, -8.0, alpha: 1.0)
    pt0 = grid.get_point(0, 0)
    check.call((pt0[0] - 12.0).abs < 0.01 && (pt0[1] + 8.0).abs < 0.01, "Mesh#set_offset 3-arg works on grid mesh (got #{pt0[0]}, #{pt0[1]})")
    check.call((pt0[7] - 1.0).abs < 0.05, "Mesh#set_offset(alpha: 1.0) treats 1.0 as 1/255 without auto-detection (got alpha=#{pt0[7]})")
    check.call(!grid.respond_to?(:[]) && !grid.respond_to?(:reset_deform!) && !grid.respond_to?(:reset!), "Mesh#[] / Mesh#reset_deform! / Mesh#reset! aliases are removed")
    grid.reset
    check.call((grid.get_point(0, 0)[0] - 0.0).abs < 0.01, "Mesh#reset restores base vertex position")

    # 2. Mesh.polygon negative coordinates UV normalization & 8-float [x,y,u,v,r,g,b,alpha] 0..255 consistency
    neg_poly = Mesh.polygon([[-50, -50, 0.0, 0.0, 200, 100, 50, 1], [50, -50], [50, 50], [-50, 50]])
    uv0 = neg_poly.get_vertex(0)
    uv2 = neg_poly.get_vertex(2)
    check.call((uv0[2] - 0.0).abs < 0.01 && (uv0[3] - 0.0).abs < 0.01, "Mesh.polygon negative vertex maps to U=0,V=0 (got #{uv0[2]},#{uv0[3]})")
    check.call((uv2[2] - 1.0).abs < 0.01 && (uv2[3] - 1.0).abs < 0.01, "Mesh.polygon max vertex maps to U=1,V=1 (got #{uv2[2]},#{uv2[3]})")
    check.call((uv0[4] - 200.0).abs < 1.0 && (uv0[5] - 100.0).abs < 1.0 && (uv0[6] - 50.0).abs < 1.0 && (uv0[7] - 1.0).abs < 0.5, "Mesh#get_vertex returns [x,y,u,v,r,g,b,alpha] in 0..255 (got #{uv0[4..7].inspect})")

    # Mesh.ring inner_radius strictly 0..1 ratio (no >1.0 pixel auto-detect)
    ring_clamped = Mesh.ring(50, slices: 8, rings: 1, inner_radius: 20.0)
    rp_in = ring_clamped.get_point(0, 0)
    rp_out = ring_clamped.get_point(0, 1)
    check.call((rp_in[0] - rp_out[0]).abs < 0.01 && (rp_in[1] - rp_out[1]).abs < 0.01, "Mesh.ring inner_radius clamps >1.0 to ratio 1.0 (no px auto-detect)")

    # 3. Zenoo::VertexBuffer#update & InstanceBuffer#update with offset: 0 preserve buffer byte capacity
    check.call(TOPLEVEL_VERTEX_BUFFER_HIDDEN, "VertexBuffer is not exposed at top-level Object")
    raw_buf = ([0.0] * (8 * 4)).pack("f*")
    raw_mesh = Zenoo::VertexBuffer.new(data: raw_buf, count: 4, pipeline: :sprite, width: 32, height: 32)
    one_vert = ([1.0] * 8).pack("f*")
    raw_mesh.update(one_vert, offset: 0)
    check.call(raw_mesh.instance_variable_get(:@data).bytesize == raw_buf.bytesize, "VertexBuffer#update(offset: 0) preserves buffer size")
    check.call(raw_mesh.count == 4, "VertexBuffer#update(offset: 0) preserves total vertex count")

    inst_buf = InstanceBuffer.new(
      data: ([0.0] * (8 * 5)).pack("f*"),
      count: 5,
      layout: Backend::Layout::POS2_UV2_COLOR4
    )
    inst_buf.update(([2.0] * 8).pack("f*"), offset: 0)
    check.call(inst_buf.instance_variable_get(:@data).bytesize == 5 * 8 * 4, "InstanceBuffer#update(offset: 0) preserves buffer capacity")

    # 4. Canvas defaults to [255,255,255,255] & Canvas#to_mesh single explicit width preserves non-square path height + round cap drawing
    cv = Canvas.new
    check.call(cv.fill_style == [255, 255, 255, 255] && cv.stroke_style == [255, 255, 255, 255], "Canvas defaults fill_style and stroke_style to 0..255 white")
    non_sq_mesh = cv.to_mesh(width: 200) do |c|
      c.fill_style = :red
      c.rect(0, 0, 200, 60)
      c.fill
    end
    check.call(non_sq_mesh.width == 200.0 && (non_sq_mesh.height - 60.0).abs < 0.01, "Canvas#to_mesh(width: 200) does not force square height (got #{non_sq_mesh.width}x#{non_sq_mesh.height})")

    # 5. ParticleEmitter: clear resets instance_buffer count, fill_loop_pool! clears old slots, world-space draw(x:,y:)
    emitter = ParticleEmitter.new(10, 20, max_particles: 32)
    emitter.burst(10)
    check.call(emitter.used_count == 10, "ParticleEmitter burst sets used_count=10")
    emitter.clear
    check.call(emitter.used_count == 0, "ParticleEmitter#clear resets used_count=0")
    ib_cnt = emitter.instance_variable_get(:@instance_buffer).count
    check.call(ib_cnt == 0, "ParticleEmitter#clear resets instance_buffer count=0 (got #{ib_cnt})")
    emitter.fill_loop_pool!(12)
    check.call(emitter.used_count == 12 && emitter.loop_mode == true, "ParticleEmitter#fill_loop_pool! populates exact loop count")

    # 6. Tilemap: add_layer updates rows/cols, refresh_size! shrinks, Camera draw & draw_row_extras Y, resolve_collision Shape
    t_img = Image.new(16, 16, :white)
    tall_img = Image.new(16, 48, :blue)
    tm = Tilemap.new([t_img, tall_img], tile_width: 16, tile_height: 16)
    check.call(tm.max_tall_tile_rows == 2, "Tilemap#max_tall_tile_rows detects 48px tall tile overhangs as 2 rows (got #{tm.max_tall_tile_rows})")
    layer = tm.add_layer(:ground, [[0, 0, 0, 0], [0, 0, 0, 0]], y_sort: true)
    check.call(tm.rows == 2 && tm.cols == 4, "Tilemap#add_layer updates Tilemap @rows/@cols (got #{tm.rows}x#{tm.cols})")

    layer.data = [[0, 0], [1, 0]]
    check.call(layer.cols == 2 && layer.rows == 2, "Tilemap::Layer#refresh_size! shrinks cols from 4 to 2 (got #{layer.cols})")

    tm.set_tile(0, solid: true)
    shape_probe = Collision::Circle.new(8, 8, 6)
    begin
      tm.resolve_collision(shape_probe)
      check.call(true, "Tilemap#resolve_collision handles Collision::Shape without NoMethodError")
    rescue => e
      check.call(false, "Tilemap#resolve_collision raised #{e.class}: #{e.message}")
    end

    custom_cam = Camera.new(x: 0, y: 0)
    orig_win_draw = Window.method(:draw)
    Window.define_singleton_method(:draw) do |x, y, image = nil, **opts|
      drawn_tall_ys << y if image.equal?(tall_img)
      orig_win_draw.call(x, y, image, **opts)
    end

    # 7. Image get_pixel/set_pixel (no []/[]=), Tilemap.tile degrees-only & y_sort cleanup, SkinnedMesh/Sound alias removal
    check.call(!t_img.respond_to?(:[]) && !t_img.respond_to?(:[]=), "Image#[] and Image#[]= are removed")
    t_img.set_pixel(1, 1, [12, 34, 56, 200])
    px = t_img.get_pixel(1, 1)
    check.call(px.r == 12 && px.g == 34 && px.b == 56 && px.a == 200, "Image#set_pixel and Image#get_pixel read/write 0..255 Color (got #{px.to_a.inspect})")

    rot_90 = Tilemap.tile(5, rotate: 90)
    rot_step1 = Tilemap.tile(5, rotate: 1)
    check.call((rot_90 & Tilemap::ROT_90) == Tilemap::ROT_90 && ((rot_step1 >> Tilemap::ROT_SHIFT) & Tilemap::ROT_MASK) == 0, "Tilemap.tile(rotate:) only accepts degrees (rotate: 1 yields 0)")
    floor_layer = tm.add_layer(:floor_check, [[0]], y_sort: :floor)
    top_layer = tm.add_layer(:top_check, [[0]], y_sort: :top)
    check.call(floor_layer.y_sort == true && top_layer.y_sort == false, "Tilemap::Layer accepts :floor/true for y_sort, not :top")
    check.call(!SkinnedMesh.instance_methods.include?(:rebind!) && !Sound.instance_methods.include?(:loop_start_pcm), "SkinnedMesh#rebind! and Sound#loop_start_pcm aliases are removed")

    # 8. Camera width:/height: virtual viewport bounds clamp independently of OS Window size
    cam_virtual = Camera.new(x: 780.0, y: 450.0, width: 320, height: 180, offset_x: 160, offset_y: 90, bounds: [0, 0, 1000, 600])
    check.call((cam_virtual.x - 780.0).abs < 0.01 && (cam_virtual.y - 450.0).abs < 0.01, "Camera with virtual width:/height: does not clamp to larger OS Window (got #{cam_virtual.x}, #{cam_virtual.y})")
    cam_virtual.x = 2000.0
    cam_virtual.y = 2000.0
    check.call((cam_virtual.x - 840.0).abs < 0.01 && (cam_virtual.y - 510.0).abs < 0.01, "Camera with virtual width:/height: clamps to virtual max_x/max_y (got #{cam_virtual.x}, #{cam_virtual.y})")
    cam_asym = Camera.new(x: 2000.0, y: 0.0, offset_x: 160, bounds: [0, 0, 1000, 600])
    check.call((cam_asym.x - 520.0).abs < 0.01, "Camera without width: still clamps asymmetric offset_x against Window.width (got #{cam_asym.x})")

    # 9. Font get_glyph 11-element array, supplementary codepoint non-collision, explicit sdf/bitmap mode, atlas_generation
    f = Font.default
    g_ascii = f.get_glyph("A", 20, true)
    g_supp = f.get_glyph(0x10041, 20, true) # Same low 16 bits as 'A' (0x0041) -> old hash collided!
    g_bmp = f.get_glyph("A", 20, false)
    check.call(g_ascii.is_a?(Array) && g_ascii.length == 11 && g_ascii[10] == false, "Font#get_glyph(sdf: true) returns 11-element SDF glyph")
    check.call(g_bmp.is_a?(Array) && g_bmp.length == 11 && g_bmp[10] == true, "Font#get_glyph(sdf: false) returns 11-element bitmap glyph")
    check.call(g_supp.nil? || !g_supp.equal?(g_ascii), "Font glyph cache does not collide codepoints across UTF planes")
    check.call(Native::FontHelper.atlas_generation >= 1, "FontHelper.atlas_generation is initialized >= 1")

    # 10. Image sub_image.clear preserves outside pixels, R8 pixel sync/read, raw_set_pixels bounds guard
    rt_img = Image.new(16, 16)
    rt_img.clear(:blue)
    sub_rt = rt_img.sub_image(4, 4, 8, 8)
    sub_rt.clear(:red)
    Backend.flush_pending_images
    px_out = rt_img.get_pixel(0, 0)
    px_in = rt_img.get_pixel(6, 6)
    check.call(px_out.b > 200 && px_in.r > 200 && px_in.b < 100, "SubImage#clear draws only into sub-region with blend: :none (out=#{px_out.to_a.inspect}, in=#{px_in.to_a.inspect})")

    r8_img = Native::Image.create_r8(8, 8)
    r8_img.raw_set_pixel_rgba(2, 3, 177, 0, 0, 255)
    r8_img.sync
    r8_img2 = r8_img.clone
    check.call((r8_img2.get_pixel(2, 3).r - 177).abs <= 1, "R8 Image sync & read-back preserves pixel byte value (got #{r8_img2.get_pixel(2, 3).to_a.inspect})")

    short_raised = false
    begin
      rt_img.raw_set_pixels("tiny")
    rescue ArgumentError
      short_raised = true
    end
    check.call(short_raised, "Native::Image#raw_set_pixels raises ArgumentError on short buffer")

    draw_buf_raised = false
    begin
      Native::Renderer.draw_buffer(Backend::Topology::TRIANGLES, Backend::Layout::POS2_COLOR4, Backend::Divisor::POS2_COLOR4, 0, "short", 1, nil, nil)
    rescue ArgumentError
      draw_buf_raised = true
    end
    check.call(draw_buf_raised, "Native::Renderer.draw_buffer raises ArgumentError on short data buffer")

    # 11. SkinnedMesh#weight_mode= updates active_bone_count & renders cleanly
    sb1 = Bone.new(10, 10, length: 20)
    sb2 = Bone.new(20, 0, length: 20, parent: sb1)
    sm_img = Image.new(32, 32, :white)
    sm = SkinnedMesh.new(sm_img, bones: [sb1, sb2], weight_mode: :auto)
    sm.weight_mode = :rgba
    check.call(sm.weight_mode == :rgba, "SkinnedMesh#weight_mode= updates reader attribute")
    sm.draw

    # 12. SoundEffect zero-duration / synthesize_pcm & Sound fade/pause
    se0 = SoundEffect.tone(440, 0.0)
    check.call(se0.is_a?(Sound), "SoundEffect.tone with 0 duration returns valid Sound")
    se_sw = SoundEffect.sweep(220, 440, 0.05)
    check.call(se_sw.is_a?(Sound), "SoundEffect.sweep(0.05) creates Sound cleanly")
    se_syn = SoundEffect.synthesize(wave: :square, freq: 440, sustain: 0.03, decay: 0.02)
    check.call(se_syn.is_a?(Sound), "SoundEffect.synthesize(wave: :square) creates Sound cleanly")
    Audio.pause_all
    Audio.resume_all

    # 13. Scene transition with multi-layer freeze/live & fade
    Scene.change { Window.draw_rect(0, 0, 20, 20, color: :white) }
    Scene.push(below: :freeze, fade: 0.1, color: :red) { Window.draw_rect(10, 10, 20, 20, color: :blue) }

    # 14. Re-entrant on-demand flush_image during active outer batching
    pending_img = Image.new(32, 32)
    Image.render_to(pending_img) do
      Window.clear(:clear)
      Window.draw_rect(0, 0, 16, 16, color: :red)
      Window.draw_rect(16, 16, 16, 16, color: :blue)
    end
    Window.draw_text(10, 10, "Batch1", size: 16, color: :white)
    Window.draw_text(10, 30, "Batch2", size: 16, color: :white)
    Window.draw(50, 50, pending_img)
    check.call(true, "Queued batched text before pending Image draw for re-entrant flush safety")

    # 15. Asymmetric FBO render_to + sub_image get_pixel / clone upright orientation
    asym_img = Image.new(16, 16)
    asym_img.clear(:blue)
    Image.render_to(asym_img) { Window.draw_rect(0, 0, 8, 4, color: :red) }
    Backend.flush_pending_images
    sub_top = asym_img.sub_image(0, 0, 8, 4)
    sub_bot = asym_img.sub_image(0, 12, 8, 4)
    check.call(asym_img.get_pixel(2, 1).r > 200 && asym_img.get_pixel(2, 14).b > 200,
               "FBO render_to + get_pixel reads top-left upright (top=#{asym_img.get_pixel(2, 1).to_a.inspect}, bot=#{asym_img.get_pixel(2, 14).to_a.inspect})")
    check.call(sub_top.get_pixel(2, 1).r > 200 && sub_bot.get_pixel(2, 1).b > 200,
               "sub_image#get_pixel reads correct upright region (top=#{sub_top.get_pixel(2, 1).to_a.inspect}, bot=#{sub_bot.get_pixel(2, 1).to_a.inspect})")
    sub_clone = sub_top.clone
    check.call(sub_clone.get_pixel(2, 1).r > 200, "sub_image#clone preserves upright pixels (got=#{sub_clone.get_pixel(2, 1).to_a.inspect})")

    # 16. Image.render_to inside Window.clip(local: true) isolates clip stack & offset
    clip_offscreen = Image.new(16, 16)
    clip_offscreen.clear(:blue)
    Window.clip(100, 100, 32, 32, local: true) do
      Image.render_to(clip_offscreen) do
        Window.draw_rect(0, 0, 16, 16, color: :green)
      end
    end
    Backend.flush_pending_images
    px_clip_off = clip_offscreen.get_pixel(8, 8)
    check.call(px_clip_off.g > 200 && px_clip_off.r < 100,
               "Image.render_to inside Window.clip(local: true) renders into offscreen Image without leaking or shifting (got=#{px_clip_off.to_a.inspect})")

    # 17. Tilemap#collide? supports standalone Sprite collider
    h_tm_sp = Sprite.new(8, 8)
    h_tm_sp.set_collider(:circle, radius: 5)
    check.call(tm.collide?(h_tm_sp) == true, "Tilemap#collide? detects standalone Sprite collider")

    # 18. Shader.new(...).is_a?(Shader)
    custom_sh = Shader.new(Shaders::DEFAULT_SPRITE_FRAGMENT)
    check.call(custom_sh.is_a?(Shader), "Shader.new(...).is_a?(Shader) is true")

    # 19. Image#apply_filter! preserves sub_image identity and only modifies sub-region
    sub_host = Image.new(16, 16)
    sub_host.clear([0, 0, 255, 255])
    sub_target = sub_host.sub_image(4, 4, 8, 8)
    invert_frag = <<~GLSL
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      uniform sampler2D u_texture;
      out vec4 fragColor;
      void main() {
          vec4 c = texture(u_texture, v_uv);
          fragColor = vec4(1.0 - c.rgb, c.a) * v_color;
      }
    GLSL
    invert_sh = Shader.new(invert_frag)
    sub_target.apply_filter!(invert_sh)
    check.call(sub_target.sub_image? == true, "Image#apply_filter! keeps sub_image? == true")
    check.call(sub_host.get_pixel(0, 0).b > 200 && sub_host.get_pixel(0, 0).r < 50, "Image#apply_filter! on sub_image preserves outside pixels")
    check.call(sub_host.get_pixel(6, 6).r > 200 && sub_host.get_pixel(6, 6).g > 200 && sub_host.get_pixel(6, 6).b < 50,
               "Image#apply_filter! on sub_image updates sub-region pixels (got=#{sub_host.get_pixel(6, 6).to_a.inspect})")

    # 20. Font#advance_x / text_width cache does not collide across high codepoints or fractional sizes
    adv_a = f.advance_x(0x0041, 20.0)
    adv_b = f.advance_x(0x40040, 20.0)
    adv_20 = f.advance_x("W", 20.0)
    adv_20_2 = f.advance_x("W", 20.2)
    check.call(adv_20 != adv_20_2, "Font#advance_x distinguishes 20.0 vs 20.2 (#{adv_20} vs #{adv_20_2})")
    check.call(f.instance_variable_get(:@advance_cache).key?(20.2), "Font#advance_x keys cache by exact Float size")
    check.call(adv_a > 0.0 && adv_b > 0.0, "Font#advance_x handles supplementary codepoints without bit folding")

    # 20b. Window.draw_text block receives 0..255 [r, g, b, a] for CharContext#color and outline_color
    seen_txt_col = nil
    seen_out_col = nil
    Window.draw_text(10, 10, "A", font: f, size: 16, color: [10, 20, 30, 200], outline_width: 2.0, outline_color: [40, 50, 60, 250]) do |c|
      seen_txt_col ||= c.color.dup
      seen_out_col ||= c.outline_color.dup
      c.color = [255, 100, 50, 255]
    end
    check.call(seen_txt_col == [10, 20, 30, 200], "CharContext#color uses 0..255 RGBA (got #{seen_txt_col.inspect})")
    check.call(seen_out_col == [40, 50, 60, 250], "CharContext#outline_color uses 0..255 RGBA (got #{seen_out_col.inspect})")

    # 21. ParticleEmitter continuous emit shrinks used_count, burst alpha=0 tint, ParticleSystem#draw without update
    pe_cont = ParticleEmitter.new(0, 0, max_particles: 32, emitting: true, emission_rate: 1.0, lifetime: 3.0, lifetime_var: 0.0)
    10.times { pe_cont.update }
    pe_cont.emitting = false
    6.times { pe_cont.update }
    check.call(pe_cont.used_count == 0, "ParticleEmitter#update shrinks used_count to 0 after particles expire (got=#{pe_cont.used_count})")

    pe_cont.burst(2, color: [255, 10, 20, 0])
    ib_cont = pe_cont.instance_variable_get(:@instance_buffer)
    check.call(ib_cont.count == 2, "ParticleEmitter#burst writes 2 particles")

    ps_move = ParticleSystem.new(
      50, 50,
      emitting: false, lifetime: 60.0, lifetime_var: 0.0, speed: 0.0, speed_var: 0.0, wobble_amp: 0.0,
      shape: :box, blend: :alpha, start_size: 16.0, end_size: 16.0, size_var: 0.0,
      fade_in: 0.0, fade_out: 0.0, color_var: 0.0,
      start_color: :white, mid_color: :white, end_color: :white
    )
    ps_move.burst(1)
    ps_move.x = 300.0
    ps_move_img = Image.new(360, 100)
    ps_move_img.clear([0, 0, 0, 255])
    Image.render_to(ps_move_img) { ps_move.draw(camera: false) }
    Backend.flush_pending_images
    check.call(ps_move.emitters[0].x == 0.0 && ps_move.emitters[0].world_x == 300.0, "ParticleSystem child emitter tracks owner world_x while keeping local x=0")
    check.call(ps_move_img.get_pixel(50, 50).r > 200 && ps_move_img.get_pixel(300, 50).r == 0, "ParticleSystem#draw keeps world-space emitted particle at (50, 50) without warping to (300, 50)")

    # 21b. ParticleEmitter spark align_to_velocity at age=0 does not over-stretch from wobble rad_dir discontinuity
    spark_img = Image.new(160, 160)
    spark_img.clear([0, 0, 0, 255])
    pe_spark = ParticleEmitter.new(
      0, 0,
      max_particles: 32, emitting: false, shape: :spark, blend: :add,
      lifetime: 20.0, speed: 5.0, speed_var: 0.0, spread: 360.0, drag: 0.067,
      align_to_velocity: true, stretch: 2.8, start_size: 7.0, end_size: 1.0,
      fade_in: 0.0, wobble_amp: 15.0, wobble_freq: 0.05
    )
    pe_spark.burst(24, x: 80.0, y: 80.0, color: Color::WHITE)
    Image.render_to(spark_img) { pe_spark.draw(camera: false) }
    Backend.flush_pending_images
    edge_max_r = [
      spark_img.get_pixel(4, 80).r,
      spark_img.get_pixel(156, 80).r,
      spark_img.get_pixel(80, 4).r,
      spark_img.get_pixel(80, 156).r
    ].max
    center_has_lit = false
    (50..110).step(2) do |sy|
      (50..110).step(2) do |sx|
        if spark_img.get_pixel(sx, sy).r > 50
          center_has_lit = true
          break
        end
      end
      break if center_has_lit
    end
    check.call(edge_max_r == 0, "ParticleEmitter spark at age=0 does not over-stretch to 76px edge (max_r=#{edge_max_r})")
    check.call(center_has_lit, "ParticleEmitter spark at age=0 still draws particles near center")

    # 22. SkinnedMesh records bind_tl_x/y in bind! and translates via view_vec when x=/y= changes
    sm.x = 120.0
    sm.y = 80.0
    sm.draw
    check.call(sm.instance_variable_get(:@bind_tl_x) != 120.0, "SkinnedMesh preserves original bind origin separate from moved x/y")

    # 22b. ParticleSystem owner rotation, alpha, vanish & apply_preset
    ps_rot = ParticleSystem.new(40, 60)
    ps_rot.alpha = 128
    pe_child = ps_rot.add_emitter(
      max_particles: 16,
      emitting: true, emission_rate: 1.0,
      spawn_shape: :point, lifetime: 30.0, lifetime_var: 0.0,
      speed: 4.0, speed_var: 0.0, spread: 0.0,
      gravity_x: 0.0, gravity_y: 0.0, drag: 0.0, wobble_amp: 0.0,
      start_size: 14.0, end_size: 14.0, size_var: 0.0,
      fade_in: 0.0, fade_out: 0.0, color_var: 0.0,
      start_color: :white, mid_color: :white, end_color: :white,
      shape: :box, blend: :alpha, angle: 0.0
    )
    pe_child.x = 10.0
    check.call(pe_child.is_a?(Sprite), "ParticleEmitter is a Sprite")
    ps_rot.angle = 90.0
    ps_rot.update
    pe_child.emitting = false
    10.times { ps_rot.update }
    pe_h_img = Image.new(120, 140)
    pe_h_img.clear([0, 0, 0, 255])
    Image.render_to(pe_h_img) { ps_rot.draw }
    Backend.flush_pending_images
    px_em_rot = pe_h_img.get_pixel(40, 110)
    check.call(px_em_rot.r.between?(100, 155), "ParticleSystem propagates owner rotation (90 deg) and alpha (~128) to emitter via update/draw (got #{px_em_rot.to_a.inspect})")
    ps_rot.vanish
    check.call(pe_child.vanished?, "ParticleEmitter#vanished? becomes true when owning ParticleSystem vanishes")

    ps_child = ParticleSystem.preset(:fire, 5, 5)
    check.call(ps_child.is_a?(Sprite) && ps_child.emitters.length == 3, "ParticleSystem.preset is a Sprite")
    old_first_em = ps_child.emitters[0]
    ps_child.apply_preset(:sparks)
    check.call(ps_child.emitters.length == 1 && !ps_child.emitters.include?(old_first_em), "ParticleSystem#apply_preset replaces old emitters")
    ps_child.update
    ps_child.draw
    ps_child.vanish
    check.call(ps_child.vanished? && ps_child.emitters[0].vanished?, "ParticleSystem and child emitters vanish with parent")

    # 22c. SkinnedMesh < Sprite (standalone alpha & bone-driven translation without double-transform)
    sk_parent = Bone.new(20, 20, length: 40)
    sk_child_bone = Bone.new(40, 0, length: 40, parent: sk_parent)
    sk_img = Image.new(80, 30)
    sk_img.clear([255, 255, 255, 255])
    sk_skin = SkinnedMesh.new(
      sk_img,
      bones: [sk_parent, sk_child_bone],
      anchor: :center_left,
      div_x: 4,
      div_y: 2
    )
    check.call(sk_skin.is_a?(Sprite), "SkinnedMesh is a Sprite")
    sk_parent.x = 70.0
    sk_skin.alpha = 128
    sk_fbo = Image.new(200, 60)
    sk_fbo.clear([0, 0, 0, 255])
    Image.render_to(sk_fbo) { sk_skin.draw }
    Backend.flush_pending_images
    px_sk_moved = sk_fbo.get_pixel(80, 20)
    px_sk_old   = sk_fbo.get_pixel(30, 20)
    px_sk_far   = sk_fbo.get_pixel(165, 20)
    check.call(px_sk_moved.r.between?(100, 155) && px_sk_old.r == 0 && px_sk_far.r == 0,
               "SkinnedMesh < Sprite respects alpha (~128) and translates via bones without double-transform (x80=#{px_sk_moved.to_a.inspect}, x30=#{px_sk_old.to_a.inspect}, x165=#{px_sk_far.to_a.inspect})")
    sk_skin.visible = false
    sk_fbo.clear([0, 0, 0, 255])
    Image.render_to(sk_fbo) { sk_skin.draw }
    Backend.flush_pending_images
    check.call(sk_fbo.get_pixel(80, 20).r == 0, "SkinnedMesh < Sprite skips draw when visible=false")
    sk_skin.vanish
    check.call(sk_skin.vanished?, "SkinnedMesh#vanished? becomes true after vanish")

    # 23. VertexBuffer#count= 0, InstanceBuffer.new(count: 0) -> update, Mesh#dup & VertexBuffer composition
    raw_mesh.count = 0
    check.call(raw_mesh.count == 0 && raw_mesh.native_mesh.vertex_count == 0, "VertexBuffer#count= 0 updates native vertex_count to 0 without binary data")
    ib_zero = InstanceBuffer.new(data: nil, count: 0, layout: Backend::Layout::POS2_UV2_COLOR4)
    ib_zero.update(([1.0] * 8).pack("f*"), count: 1)
    check.call(!ib_zero.native_buffer.nil? && ib_zero.count == 1, "InstanceBuffer.new(count: 0) creates native_buffer on update")
    dup_grid = grid.dup
    dup_grid.set_offset(0, 50.0, 50.0)
    check.call((grid.get_point(0, 0)[0] - 0.0).abs < 0.01 && (dup_grid.get_point(0, 0)[0] - 50.0).abs < 0.01,
               "Mesh#dup creates independent vertex and native buffers")
    # Composition checks: Mesh wraps Zenoo::VertexBuffer without exposing raw VBO mutators or legacy Image methods
    check.call(grid.vertex_buffer.is_a?(Zenoo::VertexBuffer), "Mesh composes a Zenoo::VertexBuffer internally")
    check.call(!grid.respond_to?(:update) && !grid.respond_to?(:pipeline=), "Mesh does not expose raw VertexBuffer update/pipeline=")
    check.call(!grid.respond_to?(:x) && !grid.respond_to?(:texture_width) && !grid.respond_to?(:sub_image?),
               "Mesh removes legacy Image compatibility methods (x, texture_width, sub_image?)")
    m_ctor = Mesh.new(t_img, cols: 2, rows: 2)
    check.call(m_ctor.cols == 2 && m_ctor.rows == 2 && m_ctor.vertex_count == 9 && m_ctor.vertex_buffer.is_a?(Zenoo::VertexBuffer),
               "Mesh.new(image, cols:, rows:) matches Mesh.grid")

    # Ribbon extension checks (push trail mode & set_points spine mode)
    rib = Ribbon.new(t_img, max_points: 4, width: 16.0, fade: true, taper: true, blend: :add)
    rib.push(10.0, 20.0)
    rib.draw # 1 point only -> safely skipped
    rib.push(30.0, 20.0)
    rib.push(50.0, 40.0)
    rib.draw
    check.call(rib.points.length == 3 && rib.mesh.cols == 3, "Ribbon#push tracks trail points and updates underlying Mesh")
    rib.set_points([[0.0, 0.0], [40.0, 0.0], [80.0, 0.0]], width: [20.0, 12.0, 4.0], fade: false)
    check.call((rib.mesh.get_point(0, 0)[1] - (-10.0)).abs < 0.01, "Ribbon#set_points builds normal-extruded vertices")
    dup_dirty = dup_grid.dup
    dup_dirty.sync_to_gpu_if_dirty!
    check.call((dup_dirty.get_point(0, 0)[0] - 50.0).abs < 0.01 && dup_dirty.vertex_buffer.native_mesh != dup_grid.vertex_buffer.native_mesh,
               "Mesh#dup on dirty Mesh copies latest deformed vertices to independent VertexBuffer")
    vb_spr = Sprite.new(0, 0, raw_mesh)
    vb_spr.draw
    ib_with_vb = InstanceBuffer.new(data: ([1.0] * 8).pack("f*"), count: 1, layout: Backend::Layout::POS2_UV2_COLOR4, mesh: raw_mesh, shader: Window.default_sprite_shader)
    ib_with_vb.draw
    check.call(true, "VertexBuffer works directly with Sprite and InstanceBuffer")

    # 25. Window.draw_path and Canvas#fill/stroke accept z: and blend:
    Window.draw_path(z: 5.0, blend: :add) do |c|
      c.rect(10, 10, 40, 40)
      c.fill(:white)
      c.stroke(:cyan, 2.0, z: 6.0, blend: :alpha)
    end
    check.call(true, "Window.draw_path and Canvas#fill/stroke accept z: and blend:")

    # 26. Shader.new includes GLSL compile error log in exception message
    shader_err_msg = nil
    begin
      Shader.new("invalid glsl code !!!")
    rescue RuntimeError => e
      shader_err_msg = e.message
    end
    check.call(!shader_err_msg.nil? && shader_err_msg.include?("Failed to compile shader:") && shader_err_msg.length > "Failed to compile shader:".length,
               "Shader.new includes GLSL error log in RuntimeError (got #{shader_err_msg.inspect})")

    # 24. Window.draw_path isolates Canvas style across calls
    Window.draw_path { |c| c.fill_style = :red; c.line_width = 9.0 }
    check.call(Window.canvas.fill_style == [255, 255, 255, 255] && Window.canvas.line_width == 1.0,
               "Window.draw_path restores shared Canvas styles after block")

    # 25. Sound.from_pcm stores pre-packed String in @pcm_samples
    pcm_snd = Sound.from_pcm([0.0] * 64)
    check.call(pcm_snd.instance_variable_get(:@pcm_samples).is_a?(String),
               "Sound.from_pcm retains packed binary String for polyphony voices")

    # 26. :premultiplied blend mode & :multiply premul RGB
    check.call(BlendMode::PREMULTIPLIED == 4 && Backend.normalize_blend_mode(:premultiplied) == 4,
               "BlendMode::PREMULTIPLIED == 4 and normalizes :premultiplied")

    pm_src = Image.new(16, 16)
    Image.render_to(pm_src) do
      Window.clear(:clear)
      Window.draw_rect(0, 0, 16, 16, color: [255, 255, 255, 128])
    end

    pm_dst = Image.new(16, 16)
    pm_dst.clear(:black)
    Image.render_to(pm_dst) do
      Window.draw(0, 0, pm_src, anchor: :top_left, blend: :premultiplied)
    end
    Backend.flush_pending_images
    px_pm = pm_dst.get_pixel(8, 8)
    check.call((px_pm.r - 128).abs <= 2 && (px_pm.g - 128).abs <= 2 && (px_pm.b - 128).abs <= 2,
               ":premultiplied preserves Image.render_to half-alpha luminance (~128, got #{px_pm.to_a.inspect})")

    pm_fade = Image.new(16, 16)
    pm_fade.clear(:black)
    Image.render_to(pm_fade) do
      Window.draw(0, 0, pm_src, anchor: :top_left, alpha: 128, blend: :premultiplied)
    end
    Backend.flush_pending_images
    px_pm_fade = pm_fade.get_pixel(8, 8)
    check.call((px_pm_fade.r - 64).abs <= 2 && (px_pm_fade.g - 64).abs <= 2 && (px_pm_fade.b - 64).abs <= 2,
               ":premultiplied with alpha: 128 fades RGB properly (~64, got #{px_pm_fade.to_a.inspect})")

    # Window.draw default anchor is :center
    def_src = Image.new(8, 8)
    def_src.clear(:white)
    def_dst = Image.new(16, 16)
    def_dst.clear(:clear)
    Image.render_to(def_dst) do
      Window.draw(8, 8, def_src)
    end
    Backend.flush_pending_images
    px_c = def_dst.get_pixel(8, 8)
    px_tl = def_dst.get_pixel(0, 0)
    check.call(px_c.a == 255 && px_tl.a == 0,
               "Window.draw defaults anchor to :center (center a=#{px_c.a}, top_left a=#{px_tl.a})")

    mul_bg = Image.new(32, 32)
    mul_bg.clear([128, 128, 128, 255])
    Image.render_to(mul_bg) do
      Window.draw_rect(0, 0, 10, 10, color: [255, 255, 255, 0], blend: :multiply)
      Window.draw_rect(10, 0, 10, 10, color: [255, 0, 0, 128], blend: :multiply)
      Window.draw_rect(20, 0, 10, 10, radius: 4, color: [255, 0, 0, 128], blend: :multiply)
    end
    Backend.flush_pending_images
    px_mul_trans = mul_bg.get_pixel(5, 5)
    px_mul_flat  = mul_bg.get_pixel(15, 5)
    px_mul_card  = mul_bg.get_pixel(25, 5)
    check.call((px_mul_trans.r - 128).abs <= 2 && (px_mul_trans.g - 128).abs <= 2 && (px_mul_trans.b - 128).abs <= 2,
               ":multiply transparent white [255,255,255,0] does not whiteout background (got #{px_mul_trans.to_a.inspect})")
    check.call((px_mul_flat.r - 128).abs <= 2 && (px_mul_flat.g - 64).abs <= 2 && (px_mul_flat.b - 64).abs <= 2,
               ":multiply flat rect [255,0,0,128] multiplies without whiteout (got #{px_mul_flat.to_a.inspect})")
    check.call((px_mul_card.r - 128).abs <= 2 && (px_mul_card.g - 64).abs <= 2 && (px_mul_card.b - 64).abs <= 2,
               ":multiply SDF card [255,0,0,128] multiplies without whiteout (got #{px_mul_card.to_a.inspect})")

    # 27. Sprite#draw_self animation offset with rotation, scale, parent, and Mesh
    ao_dot = Image.new(4, 4)
    ao_dot.clear(:white)
    ao_dst = Image.new(64, 64)
    ao_dst.clear(:clear)
    ao_sp = Sprite.new(32, 32, ao_dot, camera: false)
    ao_sp.scale_x = 2.0
    ao_sp.angle = 90.0
    ao_sp.add_animation(:shift, [ao_dot], wait: 1, offset_x: 10.0, offset_y: 0.0)
    ao_sp.play_animation(:shift)

    ao_parent = Sprite.new(32, 32, ao_dot, camera: false)
    ao_parent.scale_y = 2.0
    ao_parent.angle = 90.0
    ao_parent.add_animation(:shift, [ao_dot], wait: 1, offset_x: 0.0, offset_y: 10.0)
    ao_parent.play_animation(:shift)

    ao_mesh = Mesh.grid(ao_dot, cols: 1, rows: 1)
    ao_mesh_sp = Sprite.new(32, 32, ao_mesh, camera: false)
    ao_mesh_sp.angle = 180.0
    ao_mesh_sp.add_animation(:shift, [ao_mesh], wait: 1, offset_x: 10.0, offset_y: 0.0)
    ao_mesh_sp.play_animation(:shift)

    Image.render_to(ao_dst) do
      ao_sp.draw
      ao_parent.draw
      ao_mesh_sp.draw
    end
    Backend.flush_pending_images
    # ao_sp: (10*2, 0) rotated +90 deg -> (32, 52)
    # ao_parent: (0, 10*2) rotated +90 deg -> (12, 32)
    # ao_mesh_sp: (10, 0) rotated +180 deg -> (22, 32)
    check.call(ao_dst.get_pixel(32, 52).a == 255 && ao_dst.get_pixel(32, 32).a == 0,
               "Sprite#draw applies scaled & rotated animation offset (got center a=#{ao_dst.get_pixel(32, 32).a}, shifted a=#{ao_dst.get_pixel(32, 52).a})")
    check.call(ao_dst.get_pixel(12, 32).a == 255,
               "Rotated Y-scaled Sprite#draw applies animation offset (got a=#{ao_dst.get_pixel(12, 32).a})")
    check.call(ao_dst.get_pixel(22, 32).a == 255,
               "Mesh Sprite#draw_self applies rotated animation offset (got a=#{ao_dst.get_pixel(22, 32).a})")

    # 28. Bitmap font mode (sdf: false) renders drop shadow with shadow_dx/dy and shadow_blur
    bmp_sh_img = Image.new(80, 60)
    bmp_sh_img.clear([0, 0, 0, 255])
    Image.render_to(bmp_sh_img) do
      Window.draw_text(10, 10, "H", font: f, size: 24, sdf: false, color: :white,
                       shadow_dx: 8, shadow_dy: 8, shadow_color: :red)
    end
    Backend.flush_pending_images
    has_white_body = false
    has_red_shadow = false
    (0...80).each do |px|
      (0...60).each do |py|
        c = bmp_sh_img.get_pixel(px, py)
        has_white_body = true if c.r > 200 && c.g > 200 && c.b > 200
        has_red_shadow = true if c.r > 150 && c.g < 50 && c.b < 50
      end
    end
    check.call(has_white_body && has_red_shadow,
               "Bitmap font drop shadow renders both body and shadow (body=#{has_white_body}, shadow=#{has_red_shadow})")

    bmp_blur_img = Image.new(80, 60)
    bmp_blur_img.clear([0, 0, 0, 255])
    Image.render_to(bmp_blur_img) do
      Window.draw_text(10, 10, "H", font: f, size: 24, sdf: false, color: :white,
                       shadow_blur: 2.0, shadow_dx: 8, shadow_dy: 8, shadow_color: :red)
    end
    Backend.flush_pending_images
    has_blur_shadow = false
    (0...80).each do |px|
      (0...60).each do |py|
        c = bmp_blur_img.get_pixel(px, py)
        if c.r > 60 && c.g < 50 && c.b < 50
          has_blur_shadow = true
          break
        end
      end
      break if has_blur_shadow
    end
    check.call(has_blur_shadow, "Bitmap font drop shadow with shadow_blur renders shadow pixels")

    # 29. Font atlas overflow mid-frame preserves UVs for earlier queued text in the same frame
    overflow_before_img = Image.new(120, 120)
    overflow_before_img.clear([0, 0, 0, 255])
    Image.render_to(overflow_before_img) do
      Window.draw_text(10, 10, "A", font: f, size: 60, sdf: false, color: :white)
    end
    gen_before = Native::FontHelper.atlas_generation
    # Fill remaining 2048x2048 atlas space with large bitmap glyphs before flushing overflow_before_img
    fill_sizes = [220, 240, 260, 280]
    fill_cps = (0x0021..0x007E).to_a
    fill_sizes.each do |fsz|
      break if Native::FontHelper.atlas_generation > gen_before
      fill_cps.each do |cp|
        f.get_glyph(cp, fsz, false, 1.0)
        break if Native::FontHelper.atlas_generation > gen_before
      end
    end
    check.call(Native::FontHelper.atlas_generation > gen_before,
               "Font atlas overflow test triggered atlas rotation (gen #{gen_before} -> #{Native::FontHelper.atlas_generation})")
    Backend.flush_pending_images
    has_pre_overflow_white = false
    (0...120).each do |px|
      (0...120).each do |py|
        c = overflow_before_img.get_pixel(px, py)
        if c.r > 200 && c.g > 200 && c.b > 200
          has_pre_overflow_white = true
          break
        end
      end
      break if has_pre_overflow_white
    end
    check.call(has_pre_overflow_white,
               "Pre-overflow queued text renders intact after mid-frame font atlas rotation")

    overflow_after_img = Image.new(120, 120)
    overflow_after_img.clear([0, 0, 0, 255])
    Image.render_to(overflow_after_img) do
      Window.draw_text(10, 10, "B", font: f, size: 60, sdf: false, color: :white)
    end
    Backend.flush_pending_images
    has_post_overflow_white = false
    (0...120).each do |px|
      (0...120).each do |py|
        c = overflow_after_img.get_pixel(px, py)
        if c.r > 200 && c.g > 200 && c.b > 200
          has_post_overflow_white = true
          break
        end
      end
      break if has_post_overflow_white
    end
    check.call(has_post_overflow_white,
               "Post-overflow text renders intact on rotated font atlas")

    # 30. Hierarchical Sprite visual property propagation (alpha, color, z, camera, blend, shader/uniforms, direct child.draw, subclass)
    white_4 = Image.new(4, 4)
    white_4.clear(:white)
    green_4 = Image.new(4, 4)
    green_4.clear(:green)
    blue_4 = Image.new(4, 4)
    blue_4.clear(:blue)

    prop_img = Image.new(80, 40)
    prop_img.clear([0, 0, 0, 255])
    p_col = UI::Widget.new(10, 10, width: 4, height: 4, anchor: :center)
    p_col.color = :red
    p_col.alpha = 128
    c_col = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_col)
    c_col.image = white_4
    gc_col = UI::Widget.new(10, 0, width: 4, height: 4, anchor: :center, parent: c_col)
    gc_col.image = white_4
    gc_col.alpha = 128

    pa_z = UI::Widget.new(40, 10, width: 4, height: 4, anchor: :center, z: 10.0)
    pa_z_ch = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: pa_z, z: 1.0)
    pa_z_ch.image = green_4
    pb_z = UI::Widget.new(40, 10, width: 4, height: 4, anchor: :center, z: 20.0)
    pb_z_ch = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: pb_z, z: -1.0)
    pb_z_ch.image = blue_4

    Image.render_to(prop_img) do
      p_col.draw
      pb_z.draw
      pa_z.draw
    end
    Backend.flush_pending_images
    px_c_col = prop_img.get_pixel(10, 10)
    px_gc_col = prop_img.get_pixel(20, 10)
    px_z = prop_img.get_pixel(40, 10)
    check.call(px_c_col.r > 100 && px_c_col.r < 160 && px_c_col.g < 10 && px_c_col.b < 10 && px_gc_col.r > 40 && px_gc_col.r < px_c_col.r,
               "UI::Widget hierarchy multiplies color and alpha to children/grandchildren (child=#{px_c_col.to_a.inspect}, grand=#{px_gc_col.to_a.inspect})")
    check.call(px_z.b > 200 && px_z.g < 20,
               "UI::Widget hierarchy adds parent z to child relative z (got=#{px_z.to_a.inspect})")

    cam_img = Image.new(40, 40)
    cam_img.clear([0, 0, 0, 255])
    shift_cam = Camera.new(x: 120.0, y: 120.0, offset_x: 0.0, offset_y: 0.0)
    p_cam = UI::Widget.new(15, 20, width: 4, height: 4, anchor: :center, camera: false)
    p_cam_ch = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_cam)
    p_cam_ch.image = green_4
    Image.render_to(cam_img) do
      Window.camera(shift_cam) { p_cam.draw }
    end
    Backend.flush_pending_images
    px_cam = cam_img.get_pixel(15, 20)
    check.call(px_cam.g > 200 && px_cam.r < 20,
               "UI::Widget hierarchy propagates camera: false to children under active camera (got=#{px_cam.to_a.inspect})")

    blend_img = Image.new(40, 20)
    blend_img.clear([255, 0, 0, 255])
    p_blend = UI::Widget.new(8, 8, width: 4, height: 4, anchor: :center, blend: :add)
    p_b1 = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_blend)
    p_b1.image = green_4
    p_b2 = UI::Widget.new(12, 0, width: 4, height: 4, anchor: :center, parent: p_blend, blend: :alpha)
    p_b2.image = blue_4
    Image.render_to(blend_img) do
      p_blend.draw
    end
    Backend.flush_pending_images
    px_b_inh = blend_img.get_pixel(8, 8)
    px_b_ovr = blend_img.get_pixel(20, 8)
    check.call(px_b_inh.r > 200 && px_b_inh.g > 200 && px_b_ovr.r < 20 && px_b_ovr.b > 200,
               "UI::Widget hierarchy inherits parent blend and respects child override (inh=#{px_b_inh.to_a.inspect}, ovr=#{px_b_ovr.to_a.inspect})")

    tint_frag = <<~GLSL
      #version 330 core
      uniform vec4 u_tint;
      out vec4 fragColor;
      void main() {
          fragColor = u_tint;
      }
    GLSL
    blue_frag = <<~GLSL
      #version 330 core
      out vec4 fragColor;
      void main() {
          fragColor = vec4(0.0, 0.0, 1.0, 1.0);
      }
    GLSL
    sh_tint = Shader.new(tint_frag)
    sh_blue = Shader.new(blue_frag)
    sh_img = Image.new(40, 20)
    sh_img.clear([0, 0, 0, 255])
    p_sh = UI::Widget.new(8, 8, width: 4, height: 4, anchor: :center, shader: sh_tint, uniforms: { u_tint: [0.0, 1.0, 0.0, 1.0] })
    p_sh1 = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_sh)
    p_sh1.image = white_4
    p_sh2 = UI::Widget.new(12, 0, width: 4, height: 4, anchor: :center, parent: p_sh, shader: sh_blue)
    p_sh2.image = white_4
    Image.render_to(sh_img) do
      p_sh.draw
    end
    Backend.flush_pending_images
    px_sh_inh = sh_img.get_pixel(8, 8)
    px_sh_ovr = sh_img.get_pixel(20, 8)
    check.call(px_sh_inh.g > 200 && px_sh_inh.r < 20 && px_sh_ovr.b > 200 && px_sh_ovr.r < 20,
               "UI::Widget hierarchy inherits shader/uniforms and allows child shader override (inh=#{px_sh_inh.to_a.inspect}, ovr=#{px_sh_ovr.to_a.inspect})")

    sub_cls = Class.new(UI::Widget) do
      def draw
        super
      end
    end
    dir_img = Image.new(40, 20)
    dir_img.clear([0, 0, 0, 255])
    p_dir = UI::Widget.new(8, 8, width: 4, height: 4, anchor: :center)
    p_dir.color = :red
    c_dir = UI::Widget.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_dir)
    c_dir.image = white_4
    p_sub = UI::Widget.new(20, 8, width: 4, height: 4, anchor: :center)
    p_sub.color = :green
    sub_ch = sub_cls.new(0, 0, width: 4, height: 4, anchor: :center, parent: p_sub)
    sub_ch.image = white_4
    Image.render_to(dir_img) do
      c_dir.draw
      p_sub.draw
    end
    Backend.flush_pending_images
    px_dir = dir_img.get_pixel(8, 8)
    px_sub = dir_img.get_pixel(20, 8)
    check.call(px_dir.r > 200 && px_dir.g < 20 && px_sub.g > 200 && px_sub.r < 20,
               "Direct child.draw and UI::Widget subclass def draw propagate ancestor properties (dir=#{px_dir.to_a.inspect}, sub=#{px_sub.to_a.inspect})")

    # 31. Window.clip always isolates internal Z sort & flush (default z: 0.0)
    c_iso_def_img = Image.new(32, 32)
    c_iso_def_img.clear([0, 0, 0, 255])
    Image.render_to(c_iso_def_img) do
      Window.draw_rect(0, 0, 32, 32, color: :blue, z: 10.0)
      Window.clip(4, 4, 24, 24) do
        Window.draw_rect(0, 0, 12, 32, color: :green, z: 5.0)
        Window.draw_rect(12, 0, 20, 32, color: :red, z: 50.0)
      end
      Window.clip(2, 2, 28, 28) do
        Window.clip(8, 8, 12, 12) do
          Window.draw_rect(0, 0, 32, 32, color: :yellow, z: 100.0)
        end
      end
    end
    Backend.flush_pending_images
    px_cn_out  = c_iso_def_img.get_pixel(30, 16)
    px_cn_low  = c_iso_def_img.get_pixel(6, 16)
    px_cn_high = c_iso_def_img.get_pixel(22, 12)
    px_cn_nest = c_iso_def_img.get_pixel(12, 12)
    check.call(px_cn_out.b > 200 && px_cn_out.r < 20,
               "Default Window.clip clips draws outside rect (got=#{px_cn_out.to_a.inspect})")
    check.call(px_cn_low.b > 200 && px_cn_low.g < 20,
               "Default Window.clip (z: 0.0) isolates clipped draw behind outer z: 10.0 draw (got=#{px_cn_low.to_a.inspect})")
    check.call(px_cn_high.b > 200 && px_cn_high.r < 20,
               "Default Window.clip (z: 0.0) keeps inner z: 50.0 draw isolated behind outer z: 10.0 draw (got=#{px_cn_high.to_a.inspect})")
    check.call(px_cn_nest.b > 200 && px_cn_nest.r < 20,
               "Nested default Window.clip (z: 0.0) stays isolated behind outer z: 10.0 draw (got=#{px_cn_nest.to_a.inspect})")

    # Default Window.clip isolates Window.flush so parent before/after Z sort is not split
    c_flush_def_img = Image.new(32, 32)
    c_flush_def_img.clear([0, 0, 0, 255])
    Image.render_to(c_flush_def_img) do
      Window.draw_rect(0, 0, 32, 32, color: :blue, z: 10.0)
      Window.clip(4, 4, 24, 24) do
        Window.draw_rect(0, 0, 32, 32, color: :red, z: 100.0)
        Window.flush
        Window.draw_rect(0, 0, 32, 32, color: :green, z: -10.0)
      end
      Window.draw_rect(0, 0, 32, 32, color: :yellow, z: 5.0)
    end
    Backend.flush_pending_images
    px_cfd = c_flush_def_img.get_pixel(12, 12)
    check.call(px_cfd.b > 200 && px_cfd.r < 20 && px_cfd.g < 20,
               "Window.flush inside default Window.clip (z: 0.0) does not split outer Z sort (got=#{px_cfd.to_a.inspect})")

    c_iso_img = Image.new(32, 32)
    c_iso_img.clear([0, 0, 0, 255])
    Image.render_to(c_iso_img) do
      Window.draw_rect(0, 0, 32, 32, color: :blue, z: 10.0)
      Window.draw_rect(16, 0, 16, 32, color: :yellow, z: 20.0)
      Window.clip(4, 4, 24, 24, z: 15.0) do
        Window.draw_rect(0, 0, 32, 32, color: :green, z: 50.0)
        Window.draw_rect(0, 0, 32, 32, color: :red, z: 100.0)
      end
    end
    Backend.flush_pending_images
    px_ci_left  = c_iso_img.get_pixel(8, 8)
    px_ci_right = c_iso_img.get_pixel(20, 8)
    check.call(px_ci_left.r > 200 && px_ci_left.g < 20 && px_ci_right.r > 200 && px_ci_right.g > 200 && px_ci_right.b < 20,
               "Explicit Window.clip(z: 15.0) sorts internally and isolates stack level on parent queue (left=#{px_ci_left.to_a.inspect}, right=#{px_ci_right.to_a.inspect})")

    # 32. Window.flush logical Z barrier (pass separation + clip isolation + GameScene freeze snapshot)
    flush_img = Image.new(32, 32)
    flush_img.clear([0, 0, 0, 255])
    Image.render_to(flush_img) do
      Window.draw_rect(0, 0, 16, 32, color: :blue, z: 100.0)
      Window.draw_rect(0, 0, 32, 32, color: :red, z: 5000.0)
      Window.flush
      Window.draw_rect(16, 0, 16, 32, color: :green, z: -100.0)
      Window.draw_rect(24, 0, 8, 32, color: :yellow, z: 0.0)
    end
    Backend.flush_pending_images
    px_fl_left  = flush_img.get_pixel(4, 16)
    px_fl_mid   = flush_img.get_pixel(18, 16)
    px_fl_right = flush_img.get_pixel(28, 16)
    check.call(px_fl_left.r > 200 && px_fl_left.b < 20 &&
               px_fl_mid.g > 200 && px_fl_mid.r < 20 &&
               px_fl_right.r > 200 && px_fl_right.g > 200 && px_fl_right.b < 20,
               "Window.flush separates Z passes without breaking intra-pass Z sort (left=#{px_fl_left.to_a.inspect}, mid=#{px_fl_mid.to_a.inspect}, right=#{px_fl_right.to_a.inspect})")

    flush_clip_img = Image.new(32, 32)
    flush_clip_img.clear([0, 0, 0, 255])
    Image.render_to(flush_clip_img) do
      Window.draw_rect(0, 0, 32, 32, color: :blue, z: 10.0)
      Window.draw_rect(16, 0, 16, 32, color: :yellow, z: 20.0)
      Window.clip(4, 4, 24, 24, z: 15.0) do
        Window.draw_rect(0, 0, 32, 32, color: :red, z: 100.0)
        Window.flush
        Window.draw_rect(0, 0, 32, 32, color: :green, z: -10.0)
      end
    end
    Backend.flush_pending_images
    px_fc_left  = flush_clip_img.get_pixel(8, 8)
    px_fc_right = flush_clip_img.get_pixel(20, 8)
    check.call(px_fc_left.g > 200 && px_fc_left.r < 20 &&
               px_fc_right.r > 200 && px_fc_right.g > 200 && px_fc_right.b < 20,
               "Window.flush inside explicit Window.clip(z: 15.0) separates passes within clip while isolating clip Z (left=#{px_fc_left.to_a.inspect}, right=#{px_fc_right.to_a.inspect})")

    Scene.clear
    pause_cls = Class.new(Scene) do
      define_method(:call) do
        Window.draw_rect(16, 0, 16, 16, color: :green, z: 0.0, camera: false)
      end
    end
    gs_cls = Class.new(GameScene) do
      define_method(:enter) do
        self.camera = nil
      end
      define_method(:update) do
        Scene.push(pause_cls.new, below: :freeze) if frames == 1
      end
      define_method(:draw_game) do
        Window.draw_rect(0, 0, 32, 32, color: :red, z: 5000.0, camera: false)
      end
      define_method(:draw_ui) do
        Window.draw_rect(0, 16, 32, 16, color: :blue, z: 0.0)
      end
    end
    f1_img = Image.new(32, 32)
    f2_img = Image.new(32, 32)
    f1_img.clear([0, 0, 0, 255])
    f2_img.clear([0, 0, 0, 255])
    Scene.change(gs_cls.new)
    Image.render_to(f1_img) { Scene.call }
    Image.render_to(f2_img) { Scene.call }
    Backend.flush_pending_images
    px_gs_game  = f2_img.get_pixel(4, 4)
    px_gs_ui    = f2_img.get_pixel(4, 24)
    px_gs_pause = f2_img.get_pixel(24, 4)
    check.call(px_gs_game.r > 200 && px_gs_game.g < 20 && px_gs_game.b < 20 &&
               px_gs_ui.b > 200 && px_gs_ui.r < 20 && px_gs_ui.g < 20 &&
               px_gs_pause.g > 200 && px_gs_pause.r < 20 && px_gs_pause.b < 20,
               "GameScene + Scene.push(below: :freeze) snapshot preserves both game and UI layers cleanly (game=#{px_gs_game.to_a.inspect}, ui=#{px_gs_ui.to_a.inspect}, pause=#{px_gs_pause.to_a.inspect})")
    Scene.clear

    # 33. UI::Widget < Sprite inheritance (alpha propagation, Label/Divider color fix, Z find_hit, world Stage camera: true)
    ui_alpha_img = Image.new(64, 32)
    ui_alpha_img.clear([0, 0, 0, 255])
    ui_stage_g = UI::Stage.new(width: 64, height: 32)
    p_full = UI::Panel.new(0, 0, width: 32, height: 32, bg_color: [255, 255, 255, 255], border_width: 0.0, radius: 0.0, padding: 4)
    p_half = UI::Panel.new(32, 0, width: 32, height: 32, bg_color: [255, 255, 255, 255], border_width: 0.0, radius: 0.0, padding: 4)
    p_half.alpha = 128
    d_full = UI::Divider.new(width: 24, height: 8, color: :green)
    d_half = UI::Divider.new(width: 24, height: 8, color: :green)
    l_red  = UI::Label.new("W", 2, 12, size: 18, color: :red)
    p_full.add(d_full)
    p_full.add(l_red)
    p_half.add(d_half)
    ui_stage_g.add(p_full)
    ui_stage_g.add(p_half)
    Image.render_to(ui_alpha_img) { ui_stage_g.draw }
    Backend.flush_pending_images
    px_pf = ui_alpha_img.get_pixel(2, 2)
    px_ph = ui_alpha_img.get_pixel(34, 2)
    px_dv = ui_alpha_img.get_pixel(12, 8)
    max_lbl_r_diff = 0
    (12...30).each do |sy_i|
      (2...28).each do |sx_i|
        c = ui_alpha_img.get_pixel(sx_i, sy_i)
        d = c.r - c.g
        max_lbl_r_diff = d if d > max_lbl_r_diff
      end
    end
    check.call(px_pf.r > 230 && px_ph.r.between?(90, 160),
               "UI::Panel alpha propagates to panel draw cleanly (full=#{px_pf.to_a.inspect}, half=#{px_ph.to_a.inspect})")
    check.call(px_dv.g > 180 && px_dv.r < 30 && max_lbl_r_diff > 150,
               "UI::Divider and UI::Label keep explicit color instead of Sprite#initialize @color=nil overwrite (div=#{px_dv.to_a.inspect}, lbl_r_diff=#{max_lbl_r_diff})")

    # World-space UI::Stage(camera: true) renders at camera-transformed position
    w_ui_img = Image.new(64, 64)
    w_ui_img.clear([0, 0, 0, 255])
    w_stage = UI::Stage.new(width: 200, height: 200, camera: true)
    w_panel = UI::Panel.new(100, 100, width: 24, height: 24, bg_color: :blue, border_width: 0.0, radius: 0.0)
    w_stage.add(w_panel)
    w_cam = Camera.new(x: 112, y: 112, offset_x: 32, offset_y: 32)
    Image.render_to(w_ui_img) do
      Window.camera(w_cam) { w_stage.draw }
    end
    Backend.flush_pending_images
    px_wc_in  = w_ui_img.get_pixel(32, 32)
    px_wc_out = w_ui_img.get_pixel(4, 4)
    check.call(px_wc_in.b > 200 && px_wc_in.r < 20 && px_wc_out.b < 20,
               "World-space UI::Stage(camera: true) tracks Window.camera transform (in=#{px_wc_in.to_a.inspect}, out=#{px_wc_out.to_a.inspect})")

    # TextBox renders IME preedit composition highlight and accent clause underline
    ime_img = Image.new(96, 36)
    ime_img.clear([0, 0, 0, 255])
    ime_stage = UI::Stage.new(width: 96, height: 36)
    ime_tb = UI::TextBox.new("", 4, 4, width: 88, height: 28)
    ime_stage.add(ime_tb)
    ime_tb.focus!
    Native::Input.set_ime_composition("ABCD", 0, 2)
    ime_tb.on_focused_update
    Image.render_to(ime_img) { ime_stage.draw }
    Backend.flush_pending_images
    Input.set_ime_position(-1, -1)
    ime_underline_found = false
    (24...32).each do |iy|
      (10...45).each do |ix|
        px = ime_img.get_pixel(ix, iy)
        if px.b > 200 && px.g > 130 && px.r < 140
          ime_underline_found = true
          break
        end
      end
      break if ime_underline_found
    end
    check.call(ime_underline_found, "TextBox renders IME composition clause underline when composing")

    # 27. Window.draw_text scales outline_width and shadow_* with camera zoom
    txt_cam_1x = Camera.new(x: 320, y: 240, zoom: 1.0)
    txt_cam_2x = Camera.new(x: 320, y: 240, zoom: 2.0)
    Window.camera(txt_cam_1x) do
      Window.draw_text(100, 100, "Z", font: f, size: 20, outline_width: 2.0, outline_color: :black,
                       shadow_blur: 3.0, shadow_dx: 4.0, shadow_dy: 5.0)
    end
    p0_1x = [
      Window.instance_variable_get(:@_txt_p0_0),
      Window.instance_variable_get(:@_txt_p0_1),
      Window.instance_variable_get(:@_txt_p0_2),
      Window.instance_variable_get(:@_txt_p0_3)
    ]
    Window.camera(txt_cam_2x) do
      Window.draw_text(100, 100, "Z", font: f, size: 20, outline_width: 2.0, outline_color: :black,
                       shadow_blur: 3.0, shadow_dx: 4.0, shadow_dy: 5.0)
    end
    out_w_2x = Window.instance_variable_get(:@_txt_outline_w)
    p0_2x = [
      Window.instance_variable_get(:@_txt_p0_0),
      Window.instance_variable_get(:@_txt_p0_1),
      Window.instance_variable_get(:@_txt_p0_2),
      Window.instance_variable_get(:@_txt_p0_3)
    ]
    check.call((out_w_2x - 4.0).abs < 0.01 &&
               p0_1x.each_with_index.all? { |v, idx| (v - p0_2x[idx]).abs < 0.001 },
               "Window.draw_text scales outline_width and shadow_* with camera zoom (out_w_2x=#{out_w_2x}, p0_1x=#{p0_1x.inspect}, p0_2x=#{p0_2x.inspect})")

    # 28. Collision::Shape#draw_debug and Sprite#draw_collider / Sprite.draw_colliders execute cleanly in GFX loop
    dbg_sp1 = Sprite.new(80, 80, nil, width: 32, height: 24)
    dbg_sp1.set_collider(:rect, radius: 4)
    dbg_sp2 = Sprite.new(104, 80)
    dbg_sp2.set_collider(:circle, radius: 10)
    dbg_poly = Collision::Polygon.new([[0, -10], [12, 8], [-12, 8]], x: 160, y: 80)
    dbg_pt = Collision::Point.new(200, 80)
    dbg_skew_rrect = Collision::Rect.new(250, 80, 36, 20, radius: 6, angle: 20, scale_x: 1.5, scale_y: 0.8)
    Sprite.draw_colliders([dbg_sp1, dbg_sp2])
    dbg_poly.draw_debug
    dbg_pt.draw_debug
    dbg_skew_rrect.draw_debug
    check.call(true, "Collision::Shape#draw_debug and Sprite.draw_colliders render without error")

    # 29. Window primitive and draw_text alpha: option (0..255, no 0..1 auto-detection)
    alpha_img = Image.new(200, 64)
    alpha_img.clear([0, 0, 0, 255])
    seen_ctx_rgba = nil
    Image.render_to(alpha_img) do
      # Flat rect alpha=128 & alpha=1 (must be ~1/255, not 255)
      Window.draw_rect(4, 4, 20, 20, color: :white, alpha: 128)
      Window.draw_rect(28, 4, 20, 20, color: :white, alpha: 1)
      # Rounded rect with border alpha=128
      Window.draw_rect(52, 4, 24, 24, radius: 4, color: [255, 0, 0, 255], border_color: [0, 255, 0, 255], border_width: 4, alpha: 128)
      # Circle & Ellipse alpha=128
      Window.draw_circle(92, 16, 10, color: :white, alpha: 128)
      Window.draw_circle(118, 16, 12, 8, color: :white, alpha: 128)
      # Triangle flat & gradient alpha=128
      Window.draw_triangle(136, 4, 156, 4, 146, 26, color: :white, alpha: 128)
      Window.draw_triangle(160, 4, 180, 4, 170, 26, color: [:white, :white, :white], alpha: 128)
      # Line alpha=128 & alpha=0
      Window.draw_line(4, 40, 44, 40, color: :white, width: 6, alpha: 128)
      Window.draw_line(4, 52, 44, 52, color: :white, width: 6, alpha: 0)
      # Text normal & block override preserving original CharContext color while applying alpha:
      Window.draw_text(52, 34, "###", font: f, size: 22, color: :white, alpha: 128)
      Window.draw_text(112, 34, "###", font: f, size: 22, color: :white, alpha: 128) do |ctx|
        seen_ctx_rgba ||= ctx.color.dup
        ctx.color = [255, 255, 255, 255]
      end
    end
    Backend.flush_pending_images

    px_r128  = alpha_img.get_pixel(14, 14)
    px_r1    = alpha_img.get_pixel(38, 14)
    px_rr_in = alpha_img.get_pixel(64, 16)
    px_rr_bd = alpha_img.get_pixel(53, 16)
    px_c128  = alpha_img.get_pixel(92, 16)
    px_e128  = alpha_img.get_pixel(118, 16)
    px_tf128 = alpha_img.get_pixel(146, 12)
    px_tg128 = alpha_img.get_pixel(170, 12)
    px_l128  = alpha_img.get_pixel(24, 40)
    px_l0    = alpha_img.get_pixel(24, 52)
    txt_norm_max_r = (52..96).flat_map { |tx| (34..58).map { |ty| alpha_img.get_pixel(tx, ty).r } }.max
    txt_blk_max_r  = (112..156).flat_map { |tx| (34..58).map { |ty| alpha_img.get_pixel(tx, ty).r } }.max

    check.call((px_r128.r - 128).abs <= 3, "draw_rect(alpha: 128) produces ~128 luminance (got #{px_r128.to_a.inspect})")
    check.call(px_r1.r <= 5, "draw_rect(alpha: 1) treats 1 as 1/255 without auto-detection (got #{px_r1.to_a.inspect})")
    check.call((px_rr_in.r - 128).abs <= 4 && (px_rr_bd.g - 128).abs <= 20, "rounded draw_rect(alpha: 128) fades fill and border (in=#{px_rr_in.to_a.inspect}, bd=#{px_rr_bd.to_a.inspect})")
    check.call((px_c128.r - 128).abs <= 3 && (px_e128.r - 128).abs <= 3, "draw_circle(alpha: 128) fades circle and ellipse (c=#{px_c128.to_a.inspect}, e=#{px_e128.to_a.inspect})")
    check.call((px_tf128.r - 128).abs <= 3 && (px_tg128.r - 128).abs <= 3, "draw_triangle(alpha: 128) fades flat and gradient triangles (tf=#{px_tf128.to_a.inspect}, tg=#{px_tg128.to_a.inspect})")
    check.call((px_l128.r - 128).abs <= 3 && px_l0.r == 0, "draw_line(alpha: 128 / 0) fades line properly (l128=#{px_l128.to_a.inspect}, l0=#{px_l0.to_a.inspect})")
    check.call(seen_ctx_rgba == [255, 255, 255, 255], "draw_text block sees un-multiplied CharContext#color (got #{seen_ctx_rgba.inspect})")
    check.call(txt_norm_max_r.between?(90, 140) && txt_blk_max_r.between?(90, 140),
               "draw_text(alpha: 128) fades normal and block text (norm=#{txt_norm_max_r}, blk=#{txt_blk_max_r})")

    # 30. Font horizontal 2x oversampling & kerning across Font and Window.draw_text
    g_os = f.get_glyph("M", 16.0, false, 1.0)
    atlas_w_os = (g_os[3] - g_os[1]) * 2048.0
    logical_w_os = g_os[7] - g_os[5]
    check.call(g_os.length == 11 && g_os[10] == true && (atlas_w_os / logical_w_os - 2.0).abs < 0.05,
               "Small bitmap glyph uses 2x horizontal oversampling (atlas_w=#{atlas_w_os.round(2)}, logical_w=#{logical_w_os.round(2)})")

    kern_fonts = [f]
    kern_fonts << Font.new("C:/Windows/Fonts/times.ttf") if File.exist?("C:/Windows/Fonts/times.ttf")
    kern_fonts.each do |kf|
      k_av = kf.kerning("A", "V", 16.0)
      tw_av = kf.text_width("AV", 16.0)
      sum_av = kf.advance_x("A", 16.0) + kf.advance_x("V", 16.0)
      check.call(k_av < 0.0 && (tw_av - (sum_av + k_av)).abs < 0.01 && tw_av < sum_av,
                 "Font kerning & text_width apply negative kern for AV (#{File.basename(kf.path)}: kern=#{k_av.round(3)}, tw=#{tw_av.round(3)}, sum=#{sum_av.round(3)})")
    end

    kern_xs = []
    kern_probe_img = Image.new(64, 32)
    Image.render_to(kern_probe_img) do
      Window.draw_text(10, 4, "AV", font: f, size: 16, camera: false) { |ctx| kern_xs << ctx.x }
    end
    g_ka = f.get_glyph("A", 16.0, nil, 1.0)
    g_kv = f.get_glyph("V", 16.0, nil, 1.0)
    expected_x2 = 10.0 + f.advance_x("A", 16.0) + f.kerning("A", "V", 16.0) + g_kv[5]
    check.call(kern_xs.length == 2 && (kern_xs[1] - expected_x2).abs < 0.01 && (kern_xs[0] - (10.0 + g_ka[5])).abs < 0.01,
               "Window.draw_text block applies kerning & subpixel X for small oversampled bitmap (xs=#{kern_xs.inspect}, expected_x2=#{expected_x2.round(4)})")

    # 31. Newly exposed C/FFI APIs: Image.from_pixels, Font.load_memory, Window.fullscreen?/fullscreen=/toggle_fullscreen
    px_bytes = [
      255,   0,   0, 255,
        0, 255,   0, 255,
        0,   0, 255, 255,
      255, 255, 255, 128
    ].pack("C*")
    fp_img = Image.from_pixels(2, 2, px_bytes, filter: :nearest)
    check.call(fp_img.width == 2 && fp_img.height == 2 && fp_img.texture_filter == :nearest,
               "Image.from_pixels creates 2x2 image with :nearest filter")
    check.call(fp_img.get_pixel(0, 0).to_a == [255, 0, 0, 255] &&
               fp_img.get_pixel(1, 0).to_a == [0, 255, 0, 255] &&
               fp_img.get_pixel(0, 1).to_a == [0, 0, 255, 255] &&
               fp_img.get_pixel(1, 1).to_a == [255, 255, 255, 128],
               "Image.from_pixels preserves exact RGBA pixel data")
    fp_short_err = false
    begin
      Image.from_pixels(2, 2, "\x00\x00")
    rescue ArgumentError
      fp_short_err = true
    end
    fp_dim_err = false
    begin
      Image.from_pixels(0, 2, px_bytes)
    rescue ArgumentError
      fp_dim_err = true
    end
    check.call(fp_short_err && fp_dim_err, "Image.from_pixels raises ArgumentError on invalid buffer or dimensions")

    font_bytes = File.binread(f.path)
    mem_font = Font.load_memory(font_bytes)
    check.call(mem_font.path.nil? && mem_font.metrics(24)[:line_height] > 0 && mem_font.text_width("ABC", 24) > 0,
               "Font.load_memory loads font with nil path, valid metrics, and text_width")
    mem_font_img = Image.new(64, 32)
    mem_font_img.clear([0, 0, 0, 255])
    Image.render_to(mem_font_img) { Window.draw_text(4, 4, "A", font: mem_font, size: 20, color: :white, camera: false) }
    Backend.flush_pending_images
    mem_max_r = (4..28).flat_map { |tx| (4..28).map { |ty| mem_font_img.get_pixel(tx, ty).r } }.max
    check.call(mem_max_r > 150, "Font.load_memory renders text via Window.draw_text (max_r=#{mem_max_r})")
    mem_empty_err = false
    begin
      Font.load_memory("")
    rescue ArgumentError
      mem_empty_err = true
    end
    mem_bad_err = false
    begin
      Font.load_memory("not a ttf binary")
    rescue RuntimeError
      mem_bad_err = true
    end
    check.call(mem_empty_err && mem_bad_err, "Font.load_memory raises ArgumentError on empty data and RuntimeError on invalid font binary")

    Window.fullscreen = false
    check.call(Window.fullscreen? == false && Window.respond_to?(:toggle_fullscreen),
               "Window.fullscreen? / fullscreen= / toggle_fullscreen are exposed and report windowed mode")
  end

  Scene.call
  Audio.update(1.0 / 60.0)

  # Custom Camera via Window.camera block for Tilemap#draw (and extra texture draw Y check on row 1)
  Window.camera(custom_cam) { tm.draw }

  if !checked_draw_row_y
    checked_draw_row_y = true
    check.call(!drawn_tall_ys.empty? && (drawn_tall_ys.first - 8.0).abs < 0.01, "Tilemap draw_row_extras passes row Y offset (expected center_y=8.0 for row=1 tall_img 48px, got #{drawn_tall_ys.first})")
  end

  # ParticleEmitter world-space draw(x:, y:) override
  emitter.draw(x: 150, y: 120)

  # Round cap Canvas draw
  cv.begin_path
  cv.stroke_style = :cyan
  cv.line_width = 12
  cv.line_cap = :round
  cv.move_to(50, 50)
  cv.line_to(180, 50)
  cv.stroke

  non_sq_mesh.draw(20, 200)

  # Retained UI camera: false safety check under shifted Window.camera
  ui_stage ||= begin
    st = UI::Stage.new
    st.window("GfxUITest", 380, 20, width: 220, height: 180) do |w|
      w.slider("NegZero", -0.001, -1.0, 1.0, step: 0.1)
      w.divider
      w.table([["A", 60], "B"], [["1", "2"]], nil, height: 70)
    end
    st
  end
  Window.camera = custom_cam
  ui_stage.update
  ui_stage.draw
  Window.camera = nil

  if frame == 1
    persistent_cam = Camera.new(x: 321.0, y: 210.0)
    temp_cam = Camera.new(x: 999.0, y: 888.0)
    reset_fbo = Image.new(64, 64)
    Window.camera = persistent_cam
    begin
      Image.render_to(reset_fbo) do
        Window.camera(temp_cam) do
          Window.without_camera do
            Window.clip(10, 20, 30, 40, local: true, z: 5.0) do
              Window.draw_path do |c|
                c.translate(99.0, 88.0)
                c.line_width = 77.0
                raise "simulated block exception"
              end
            end
          end
        end
      end
    rescue RuntimeError
      # ブロック例外からの外部復帰を模擬
    end
  elsif frame == 2
    Window.camera = persistent_cam

    # 20. Non-SPRITE VertexBuffer transform & Canvas multi-stop gradient
    prim_verts = [0.0, 0.0, 1.0, 1.0, 1.0, 1.0,
                  20.0, 0.0, 1.0, 1.0, 1.0, 1.0,
                  0.0, 20.0, 1.0, 1.0, 1.0, 1.0]
    prim_mesh = Zenoo::VertexBuffer.new(data: prim_verts.pack("f*"), count: 3, pipeline: :triangles, width: 20, height: 20)
    Window.draw(100, 100, prim_mesh, angle: 45, scale: 1.5, color: :cyan, alpha: 200)

    Window.draw_path do |cv|
      lg = cv.create_linear_gradient(0, 0, 100, 0)
      lg.add_color_stop(0.0, :red)
      lg.add_color_stop(0.5, :yellow)
      lg.add_color_stop(1.0, :blue)
      cv.fill_style = lg
      cv.rect(50, 50, 100, 40)
      cv.fill
    end
    check.call(true, "Non-SPRITE Mesh transform and multi-stop Canvas gradient render cleanly")

    # 21. Image API consistency: color init, filter validation, lazy set_pixel sync, sub_image/slice_tiles validation, Window.clear on sub_image
    red_img = Image.new(16, 16, :red)
    rc = red_img.get_pixel(8, 8)
    check.call(rc.r == 255 && rc.g == 0 && rc.b == 0 && rc.a == 255, "Image.new(16, 16, :red) initializes pixels to red")

    nearest_img = Image.new(16, 16, filter: :nearest)
    check.call(nearest_img.texture_filter == :nearest, "Image.new(16, 16, filter: :nearest) sets nearest filter")
    check.call(!nearest_img.respond_to?(:raw_set_pixel), "Image#raw_set_pixel is removed")

    bad_flt_new = false
    begin
      Image.new(8, 8, filter: :bad)
    rescue ArgumentError
      bad_flt_new = true
    end
    check.call(bad_flt_new, "Image.new raises ArgumentError on unknown filter")

    bad_flt_set = false
    begin
      nearest_img.texture_filter = :bad
    rescue ArgumentError
      bad_flt_set = true
    end
    check.call(bad_flt_set, "Image#texture_filter= raises ArgumentError on unknown filter")

    bad_flt_def = false
    begin
      Image.default_texture_filter = :bad
    rescue ArgumentError
      bad_flt_def = true
    end
    check.call(bad_flt_def, "Image.default_texture_filter= raises ArgumentError on unknown filter")

    # Lazy set_pixel auto-sync without manual sync call
    lazy_src = Image.new(4, 4, :black)
    lazy_src.set_pixel(1, 1, :green)
    lazy_dst = Image.new(4, 4, :black)
    Image.render_to(lazy_dst) do
      Window.clear(:black)
      Window.draw(0, 0, lazy_src, anchor: :top_left)
    end
    Backend.flush_pending_images
    lc = lazy_dst.get_pixel(1, 1)
    check.call(lc.g > 200 && lc.r < 50 && lc.b < 50, "Image#set_pixel auto-syncs lazily before draw (got #{lc.r},#{lc.g},#{lc.b})")

    # sub_image validation
    sub_zero_raised = false
    begin
      red_img.sub_image(0, 0, 0, 4)
    rescue ArgumentError
      sub_zero_raised = true
    end
    check.call(sub_zero_raised, "Image#sub_image raises ArgumentError on non-positive size")

    sub_oob_raised = false
    begin
      red_img.sub_image(12, 0, 8, 4)
    rescue ArgumentError
      sub_oob_raised = true
    end
    check.call(sub_oob_raised, "Image#sub_image raises ArgumentError on out-of-bounds rect")

    # slice_tiles validation
    slice_half_raised = false
    begin
      red_img.slice_tiles(tile_width: 8)
    rescue ArgumentError
      slice_half_raised = true
    end
    check.call(slice_half_raised, "Image#slice_tiles raises ArgumentError when only tile_width given")

    slice_zero_raised = false
    begin
      red_img.slice_tiles(0, 1)
    rescue ArgumentError
      slice_zero_raised = true
    end
    check.call(slice_zero_raised, "Image#slice_tiles raises ArgumentError on non-positive counts")

    # Window.clear on sub_image preserves outside pixels and respects flush barrier for negative z
    sub_clear_host = Image.new(16, 16, :blue)
    sub_clear_view = sub_clear_host.sub_image(4, 4, 8, 8)
    Image.render_to(sub_clear_view) do
      Window.clear(:green)
      Window.draw_rect(0, 0, 2, 2, color: :red, z: -5.0)
    end
    Backend.flush_pending_images
    sc_out = sub_clear_host.get_pixel(0, 0)
    sc_bg  = sub_clear_host.get_pixel(10, 10)
    sc_fg  = sub_clear_host.get_pixel(5, 5)
    check.call(sc_out.b == 255 && sc_out.r == 0 && sc_out.g == 0, "Window.clear on sub_image preserves outside pixels")
    check.call(sc_bg.g > 100 && sc_bg.r < 50 && sc_bg.b < 50, "Window.clear on sub_image fills sub region with green")
    check.call(sc_fg.r == 255 && sc_fg.g == 0 && sc_fg.b == 0, "Window.clear on sub_image flushes barrier before negative-z draw")

    # Native::Window scale names match Window
    check.call(Native::Window.respond_to?(:scale) && Native::Window.respond_to?(:viewport_scale) && !Native::Window.respond_to?(:window_scale),
               "Native::Window uses scale / viewport_scale matching Window")
  end
end
