# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "zenoo"
require "zenoo/ext/simple3d"

include Zenoo

ENV["ZENOO_TEST_FRAMES"] ||= "3"

passed = 0
failed = 0

check = lambda do |cond, msg|
  if cond
    passed += 1
  else
    failed += 1
    warn "[FAIL] Simple3D Test: #{msg}"
  end
end

near_f = lambda { |a, b, eps = 1.0e-4| (a - b).abs < eps }

# ------------------------------------------------------------------
# 1. 数学ライブラリ検証 (Vec3 / Mat4 / Camera)
# ------------------------------------------------------------------
v1 = Simple3D::Vec3.new(1, 0, 0)
v2 = Simple3D::Vec3.new(0, 1, 0)
check.call(near_f.call(v1.dot(v2), 0.0), "Vec3#dot orthogonal")
c12 = v1.cross(v2)
check.call(near_f.call(c12.x, 0.0) && near_f.call(c12.y, 0.0) && near_f.call(c12.z, 1.0), "Vec3#cross right-handed")
check.call(near_f.call(Simple3D::Vec3.new(3, 4, 0).length, 5.0), "Vec3#length")
vn = Simple3D::Vec3.new(0, 0, 10).normalize
check.call(near_f.call(vn.z, 1.0) && near_f.call(vn.length, 1.0), "Vec3#normalize")
vl = Simple3D::Vec3.new(0, 0, 0).lerp(Simple3D::Vec3.new(10, 20, 30), 0.25)
check.call(near_f.call(vl.x, 2.5) && near_f.call(vl.y, 5.0) && near_f.call(vl.z, 7.5), "Vec3#lerp")

m_t = Simple3D::Mat4.translation(2, 3, -5)
pt_t = m_t.transform_point(Simple3D::Vec3.new(1, 1, 1))
check.call(near_f.call(pt_t.x, 3.0) && near_f.call(pt_t.y, 4.0) && near_f.call(pt_t.z, -4.0), "Mat4.translation")

m_ry = Simple3D::Mat4.rotation_y(90)
pt_ry = m_ry.transform_point(Simple3D::Vec3.new(0, 0, 1))
check.call(near_f.call(pt_ry.x, 1.0) && near_f.call(pt_ry.z, 0.0), "Mat4.rotation_y(90) deg")

m_trs = Simple3D::Mat4.trs(1, 2, 3, rx: 0, ry: 90, rz: 0, sx: 2, sy: 2, sz: 2)
pt_trs = m_trs.transform_point(Simple3D::Vec3.new(0, 0, 1))
check.call(near_f.call(pt_trs.x, 3.0) && near_f.call(pt_trs.y, 2.0) && near_f.call(pt_trs.z, 3.0), "Mat4.trs")

cam = Simple3D::Camera.new(x: 0, y: 0, z: 5, target_x: 0, target_y: 0, target_z: 0, fov: 60, aspect: 1.0)
proj_center = cam.project(0, 0, 0, width: 64, height: 64)
check.call(proj_center && near_f.call(proj_center[0], 32.0, 0.1) && near_f.call(proj_center[1], 32.0, 0.1), "Camera#project center")
proj_behind = cam.project(0, 0, 10, width: 64, height: 64)
check.call(proj_behind.nil?, "Camera#project behind returns nil")
cam.orbit(0, 0, 0, distance: 10.0, yaw: 90.0, pitch: 0.0)
check.call(near_f.call(cam.x, 10.0, 0.01) && near_f.call(cam.z, 0.0, 0.01), "Camera#orbit yaw=90")
cam.set_position(0, 0, 0).look_from_angles(0, 0)
check.call(near_f.call(cam.forward.z, -1.0, 0.01), "Camera#look_from_angles yaw=0 forward=-Z")

# ------------------------------------------------------------------
# 2. 実機 GPU ピクセル検証 (Zバッファ / 背面カリング / FBO 上下正立 / リセット)
# ------------------------------------------------------------------
initialized = false
frame = 0
fbo_depth = nil
fbo_no_depth = nil
fbo_cull = nil
fbo_flip = nil
fbo_wrap = nil

at_exit do
  if $!
    warn "[EXC] #{$!.class}: #{$!.message}\n#{$!.backtrace.first(10).join("\n")}"
  end
  check.call(frame >= 2, "Window.loop executed at least 2 frames (frame=#{frame})")
  $stderr.puts "[Simple3D] passed=#{passed}, failed=#{failed}"
  exit!(1) if failed > 0
end

# 正面(+Z)向き CCW 板
make_front_quad = lambda do |half, color|
  verts = [
    -half, -half, 0.0,  0, 0, 1,  0, 1,  color[0], color[1], color[2], 255,
     half, -half, 0.0,  0, 0, 1,  1, 1,  color[0], color[1], color[2], 255,
     half,  half, 0.0,  0, 0, 1,  1, 0,  color[0], color[1], color[2], 255,
    -half,  half, 0.0,  0, 0, 1,  0, 0,  color[0], color[1], color[2], 255
  ]
  Simple3D::Mesh3D.from_data(verts, [0, 1, 2, 0, 2, 3])
end

# 背面(-Z)向き (カメラから見ると CW) 板
make_back_quad = lambda do |half, color|
  verts = [
    -half, -half, 0.0,  0, 0, -1,  0, 1,  color[0], color[1], color[2], 255,
     half, -half, 0.0,  0, 0, -1,  1, 1,  color[0], color[1], color[2], 255,
     half,  half, 0.0,  0, 0, -1,  1, 0,  color[0], color[1], color[2], 255,
    -half,  half, 0.0,  0, 0, -1,  0, 0,  color[0], color[1], color[2], 255
  ]
  Simple3D::Mesh3D.from_data(verts, [0, 2, 1, 0, 3, 2])
end

Window.loop(320, 240, "Zenoo Simple3D Verification") do
  frame += 1

  if frame == 2
    check.call(Window.depth_test == false, "Frame boundary resets Window.depth_test to false")
    check.call(Window.cull_face == :none, "Frame boundary resets Window.cull_face to :none")

    px_depth = fbo_depth.get_pixel(32, 32)
    check.call(px_depth.b > 200 && px_depth.r < 40, "Depth buffer keeps nearer BLUE quad (got #{px_depth.r},#{px_depth.g},#{px_depth.b})")

    px_nodepth = fbo_no_depth.get_pixel(32, 32)
    check.call(px_nodepth.r > 200 && px_nodepth.b < 40, "Without depth_test later RED quad overwrites (got #{px_nodepth.r},#{px_nodepth.g},#{px_nodepth.b})")

    px_cull = fbo_cull.get_pixel(32, 32)
    check.call(px_cull.r < 30 && px_cull.g < 30 && px_cull.b < 30, "cull: :back culls CW back-facing quad (got #{px_cull.r},#{px_cull.g},#{px_cull.b})")

    px_nocull = fbo_wrap.get_pixel(32, 32)
    check.call(px_nocull.r > 200 && px_nocull.g < 40, "cull: :none draws CW back-facing quad (got #{px_nocull.r},#{px_nocull.g},#{px_nocull.b})")

    px_top = fbo_flip.get_pixel(32, 16)
    px_bot = fbo_flip.get_pixel(32, 48)
    check.call(px_top.g > 200 && px_top.r < 40, "FBO +Y maps to top half (y=16 green, got #{px_top.r},#{px_top.g},#{px_top.b})")
    check.call(px_bot.r < 30 && px_bot.g < 30 && px_bot.b < 30, "FBO bottom half stays bg color (y=48 dark, got #{px_bot.r},#{px_bot.g},#{px_bot.b})")
  end

  unless initialized
    initialized = true

    # デフォルト状態 & バリデーション
    check.call(Window.depth_test == false, "Default Window.depth_test is false")
    check.call(Window.depth_write == true, "Default Window.depth_write is true")
    check.call(Window.cull_face == :none, "Default Window.cull_face is :none")

    err_wrap = false
    begin
      Image.new(8, 8, wrap: :invalid)
    rescue ArgumentError
      err_wrap = true
    end
    check.call(err_wrap, "Image.new(wrap: :invalid) raises ArgumentError")

    err_cull = false
    begin
      Window.cull_face = :invalid
    rescue ArgumentError
      err_cull = true
    end
    check.call(err_cull, "Window.cull_face = :invalid raises ArgumentError")

    tex_rep = Image.new(16, 16, wrap: :repeat, filter: :nearest)
    check.call(tex_rep.texture_wrap == :repeat, "Image#texture_wrap returns :repeat")
    tex_rep.texture_wrap = :clamp
    check.call(tex_rep.texture_wrap == :clamp, "Image#texture_wrap= updates to :clamp")

    # プリミティブ & OBJ パース検証
    box = Simple3D::Mesh3D.box(1, 1, 1)
    plane = Simple3D::Mesh3D.plane(10, 10, cols: 2, rows: 2)
    sphere = Simple3D::Mesh3D.sphere(1.0, slices: 8, stacks: 6)
    cyl = Simple3D::Mesh3D.cylinder(0.5, 2.0, slices: 8)
    check.call(box.vertex_count == 24 && box.index_count == 36, "Mesh3D.box counts")
    check.call(plane.vertex_count == 9 && plane.index_count == 24, "Mesh3D.plane counts")
    check.call(sphere.vertex_count == 9 * 7 && sphere.index_count == 8 * 6 * 6, "Mesh3D.sphere counts")
    check.call(cyl.vertex_count > 0 && cyl.index_count > 0, "Mesh3D.cylinder counts")

    obj_src = <<~OBJ
      # simple quad without normals + negative index
      v -1 -1 0
      v  1 -1 0
      v  1  1 0
      v -1  1 0
      vt 0 0
      vt 1 0
      vt 1 1
      vt 0 1
      f -4/1 -3/2 -2/3 -1/4
    OBJ
    obj_mesh = Simple3D::Mesh3D.parse_obj(obj_src)
    check.call(obj_mesh.vertex_count == 6 && obj_mesh.index_count == 6, "Mesh3D.parse_obj quad fan & negative indices")

    # テスト用 3D カメラと板
    test_cam = Simple3D::Camera.new(x: 0, y: 0, z: 0, target_x: 0, target_y: 0, target_z: -5, fov: 60, aspect: 1.0)
    blue_quad = make_front_quad.call(2.5, [0, 0, 255])
    red_quad = make_front_quad.call(2.5, [255, 0, 0])
    back_red_quad = make_back_quad.call(2.5, [255, 0, 0])
    green_quad = make_front_quad.call(1.0, [0, 255, 0])

    # A: Zバッファ ON (手前青を先に、奥赤を後に描く -> 青が勝つ)
    fbo_depth = Image.new(64, 64, depth: true)
    check.call(fbo_depth.depth? == true, "Image(depth: true).depth? is true")
    Image.render_to(fbo_depth) do
      Window.clear([0, 0, 0, 255])
      Simple3D.render(test_cam, cull: :back) do |r|
        r.draw(blue_quad, z: -3.0, unlit: true)
        r.draw(red_quad, z: -6.0, unlit: true)
      end
    end

    # B: Zバッファ OFF (手前青を先に、奥赤を後に描く -> 赤で上書き)
    fbo_no_depth = Image.new(64, 64, depth: false)
    check.call(fbo_no_depth.depth? == false, "Image(depth: false).depth? is false")
    Image.render_to(fbo_no_depth) do
      Window.clear([0, 0, 0, 255])
      Window.depth_test = false
      Window.cull_face = :none
      blue_quad.draw(test_cam, z: -3.0, unlit: true)
      red_quad.draw(test_cam, z: -6.0, unlit: true)
    end

    # C: 背面カリング ON (CW 裏向き板 -> 背景のまま)
    fbo_cull = Image.new(64, 64, depth: true)
    Image.render_to(fbo_cull) do
      Window.clear([0, 0, 0, 255])
      Simple3D.render(test_cam, cull: :back) do |r|
        r.draw(back_red_quad, z: -4.0, unlit: true)
      end
    end

    # D: 背面カリング OFF (CW 裏向き板 -> 赤く描画)
    fbo_wrap = Image.new(64, 64, depth: true)
    Image.render_to(fbo_wrap) do
      Window.clear([0, 0, 0, 255])
      Simple3D.render(test_cam, cull: :none) do |r|
        r.draw(back_red_quad, z: -4.0, unlit: true)
      end
    end

    # E: FBO 上下正立 (+Y の緑板 -> y=16 が緑、y=48 が黒)
    fbo_flip = Image.new(64, 64, depth: true)
    Image.render_to(fbo_flip) do
      Window.clear([0, 0, 0, 255])
      Simple3D.render(test_cam, cull: :back) do |r|
        r.draw(green_quad, y: 1.5, z: -5.0, unlit: true)
      end
    end

    # フレーム境界リセット確認のため、あえて ON にして抜ける
    Window.depth_test = true
    Window.cull_face = :back
  end
end
