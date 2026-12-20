# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "zenoo"

CORE_EXT_ISOLATION = {
  ext_hidden: %i[VertexBuffer Ribbon Canvas SoundEffect Easing Tween Tweenable Tilemap UI Bone SkinnedMesh ParticleEmitter ParticleSystem VirtualPad Scene GameScene Profiler Physics PhysicsSprite].reject { |c| Object.const_defined?(c) },
  core_present: %i[Window Sprite Collision Mesh].select { |c| Object.const_defined?(c) },
  core_slimmed: (
    !Collision.const_defined?(:Hit) &&
    !Collision.respond_to?(:penetration) &&
    !Collision.respond_to?(:each_pair_spatial) &&
    !Sprite.method_defined?(:penetration) &&
    !Sprite.method_defined?(:push_out_of) &&
    !Sprite.respond_to?(:each_pair_spatial) &&
    !Mesh.respond_to?(:ring) &&
    !Mesh.respond_to?(:polygon) &&
    !Mesh.method_defined?(:set_ribbon) &&
    !Mesh.method_defined?(:texture_width)
  )
}.freeze

require "zenoo/ext/animator"
require "zenoo/ext/canvas"
require "zenoo/ext/mesh_shapes"
require "zenoo/ext/ribbon"
require "zenoo/ext/penetration"
require "zenoo/ext/spatial_hash"
require "zenoo/ext/sound_effect"
require "zenoo/ext/tween"
require "zenoo/ext/tilemap"
require "zenoo/ext/ui"
require "zenoo/ext/bone"
require "zenoo/ext/skinned_mesh"
require "zenoo/ext/particle"
require "zenoo/ext/virtual_pad"
require "zenoo/ext/scene"
require "zenoo/ext/profiler"
require "zenoo/ext/physics"

module ZenooBugTest
  include Zenoo

  class Runner
    def initialize(name)
      @name = name
      @passed = 0
      @failed = 0
    end

    def assert(cond, msg)
      if cond
        @passed += 1
      else
        @failed += 1
        warn "[FAIL] #{@name}: #{msg}"
      end
    end

    def assert_equal(expected, actual, msg)
      if expected == actual
        @passed += 1
      else
        @failed += 1
        warn "[FAIL] #{@name}: #{msg} (expected=#{expected.inspect}, actual=#{actual.inspect})"
      end
    end

    def assert_in_delta(expected, actual, eps, msg)
      if (expected - actual).abs <= eps
        @passed += 1
      else
        @failed += 1
        warn "[FAIL] #{@name}: #{msg} (expected=#{expected}, actual=#{actual}, eps=#{eps})"
      end
    end

    def summary
      puts "[#{@name}] passed=#{@passed}, failed=#{@failed}"
      @failed == 0
    end
  end

  def self.with_stubbed_singleton_method(mod, meth, impl)
    sc = mod.singleton_class
    had = mod.respond_to?(meth)
    orig = had ? sc.instance_method(meth) : nil
    sc.define_method(meth, impl)
    begin
      yield
    ensure
      if had && orig
        sc.define_method(meth, orig)
      else
        sc.remove_method(meth) rescue nil
      end
    end
  end

  def self.run_all
    ok = true
    ok &= test_canvas_and_mesh_pure
    ok &= test_sprite_bugs
    ok &= test_collision_bugs
    ok &= test_physics_bugs
    ok &= test_input_bugs
    ok &= test_ui_interaction_bugs
    ok &= test_misc_core_bugs
    ok &= test_tilemap_and_collider_debug_bugs
    ok &= test_scene_transition_bugs
    ok &= test_tilemap_physics_integration
    ok &= test_audit_fixes
    ok &= test_collision_improvements
    ok
  end

  def self.test_canvas_and_mesh_pure
    r = Runner.new("Canvas/Mesh Pure")

    # 1. Canvas :round end cap extends forward past end point
    c = Canvas.new
    c.line_cap = :round
    tris = c.send(:generate_stroke, [[0.0, 0.0], [100.0, 0.0]], 20.0, false)
    max_x = -Float::INFINITY
    min_x = Float::INFINITY
    i = 0
    while i < tris.length
      x = tris[i]
      max_x = x if x > max_x
      min_x = x if x < min_x
      i += 2
    end
    r.assert(max_x > 105.0, "Canvas :round end cap should sweep outward past x=100 (got max_x=#{max_x})")
    r.assert(min_x < -5.0, "Canvas :round start cap should sweep outward past x=0 (got min_x=#{min_x})")

    # 2. Mesh.triangulate_polygon degenerate fallback preserves triangle vertices cleanly
    degen_pts = [[0.0, 0.0], [10.0, 0.0], [20.0, 0.0], [30.0, 0.0]]
    idx = Mesh.triangulate_polygon(degen_pts)
    r.assert_equal(6, idx.length, "Degenerate 4-collinear polygon produces 2 triangles (6 indices)")
    r.assert(idx.all? { |v| v >= 0 && v < 4 }, "All triangulated indices are valid vertex indices")

    # 3. Canvas rotate/arc/ellipse & Bone.step_offset use degrees
    c_deg = Canvas.new
    c_deg.rotate(90)
    c_deg.move_to(10.0, 0.0)
    rot_pts = c_deg.instance_variable_get(:@subpaths).last.points.last
    r.assert_in_delta(0.0, rot_pts[0], 1e-4, "Canvas#rotate(90) rotates (10,0) X to 0")
    r.assert_in_delta(10.0, rot_pts[1], 1e-4, "Canvas#rotate(90) rotates (10,0) Y to 10")

    c_arc = Canvas.new
    c_arc.arc(0.0, 0.0, 10.0, 0.0, 90.0)
    arc_pts = c_arc.instance_variable_get(:@subpaths).last.points
    r.assert_in_delta(10.0, arc_pts.first[0], 1e-4, "Canvas#arc(0..90) starts at (10,0) X")
    r.assert_in_delta(0.0, arc_pts.first[1], 1e-4, "Canvas#arc(0..90) starts at (10,0) Y")
    r.assert_in_delta(0.0, arc_pts.last[0], 1e-4, "Canvas#arc(0..90) ends at (0,10) X")
    r.assert_in_delta(10.0, arc_pts.last[1], 1e-4, "Canvas#arc(0..90) ends at (0,10) Y")

    c_el = Canvas.new
    c_el.ellipse(0.0, 0.0, 20.0, 10.0, 90.0)
    el_pts = c_el.instance_variable_get(:@subpaths).last.points
    r.assert_in_delta(0.0, el_pts.first[0], 1e-4, "Canvas#ellipse(rotation: 90) starts near (0,20) X")
    r.assert_in_delta(20.0, el_pts.first[1], 1e-4, "Canvas#ellipse(rotation: 90) starts near (0,20) Y")
    r.assert_in_delta(el_pts.first[0], el_pts.last[0], 1e-3, "Canvas#ellipse defaults to full 360deg loop X")
    r.assert_in_delta(el_pts.first[1], el_pts.last[1], 1e-3, "Canvas#ellipse defaults to full 360deg loop Y")

    s0 = Bone.step_offset(0.0, stride: 50.0, lift: 25.0)
    s90 = Bone.step_offset(90.0, stride: 50.0, lift: 25.0)
    s270 = Bone.step_offset(270.0, stride: 50.0, lift: 25.0)
    r.assert_in_delta(50.0, s0[0], 1e-4, "Bone.step_offset(0) start X=stride")
    r.assert_equal(true, s0[2], "Bone.step_offset(0) is grounded")
    r.assert_in_delta(0.0, s90[0], 1e-4, "Bone.step_offset(90) mid-stance X=0")
    r.assert_equal(true, s90[2], "Bone.step_offset(90) is grounded")
    r.assert_in_delta(0.0, s270[0], 1e-4, "Bone.step_offset(270) apex X=0")
    r.assert_in_delta(-25.0, s270[1], 1e-4, "Bone.step_offset(270) apex Y=-lift")
    r.assert_equal(false, s270[2], "Bone.step_offset(270) is airborne")

    r.summary
  end

  def self.test_sprite_bugs
    r = Runner.new("Sprite Bugs")

    # 1. collider = nil should not raise NoMethodError
    sp = Sprite.new(0, 0)
    sp.set_collider(:rect, width: 32, height: 32)
    sp.collider = nil
    r.assert_equal(nil, sp.collider, "Sprite#collider= nil clears collider safely")

    # 2. width= / height= updates non-Rect collider (e.g. Circle at: :bottom_center)
    sp2 = Sprite.new(100, 100)
    sp2.instance_variable_set(:@width, 20.0)
    sp2.instance_variable_set(:@height, 20.0)
    sp2.set_collider(:circle, radius: 5, at: :bottom_center)
    before_cy = sp2.collider.center_y
    sp2.height = 60.0
    after_cy = sp2.collider.center_y
    r.assert(after_cy > before_cy + 10.0, "Circle collider at :bottom_center moves when height= changes (#{before_cy} -> #{after_cy})")

    # 3. Sprite#collide? accepts Collision::Shape (no vanished? method) and vanished Sprite
    shape_other = Collision::Rect.new(100, 100, 40, 40)
    sp2.set_collider(:rect, width: 20, height: 20)
    r.assert(sp2.collide?(shape_other), "Sprite#collide? works with Collision::Shape argument")

    vanished_other = Sprite.new(100, 100)
    vanished_other.set_collider(:rect, width: 20, height: 20)
    vanished_other.vanish
    r.assert_equal(false, sp2.collide?(vanished_other), "Sprite#collide? returns false for vanished Sprite")

    # 4. Standalone Sprite#penetration pushes self away from opponent
    hero = Sprite.new(100, 100)
    hero.set_collider(:circle, radius: 15)

    boss_fist = Sprite.new(120, 100)
    boss_fist.set_collider(:circle, radius: 15)

    hit = hero.penetration(boss_fist)
    r.assert(!hit.nil?, "Sprite#penetration detects collision on opponent Sprite")
    r.assert(hit && hit.push_x < 0.0, "Sprite#penetration pushes self (left of fist) leftwards (push_x=#{hit&.push_x})")

    # 5. Sprite with no collider returns false cleanly for collide?
    no_col_sp = Sprite.new(100, 100)
    r.assert_equal(false, no_col_sp.collide?(shape_other), "Sprite without collider does not collide")

    r.summary
  end

  def self.test_collision_bugs
    r = Runner.new("Collision Bugs")

    # 1. Rect#width=/height=/radius= mark dirty_size! & world_vertices invalidated
    rc = Collision::Rect.new(90, 90, 20, 20, radius: 0)
    r1 = rc.bounding_radius
    old_min_x, old_max_x = rc.world_vertices.map { |v| v[0] }.minmax
    old_w_span = old_max_x - old_min_x
    rc.width = 200
    new_min_x, new_max_x = rc.world_vertices.map { |v| v[0] }.minmax
    new_w_span = new_max_x - new_min_x
    r.assert_in_delta(200.0, new_w_span, 0.001, "Rect#width= updates world_vertices span (#{old_w_span} -> #{new_w_span})")
    r.assert(rc.bounding_radius > r1 * 2.0, "Rect#width= updates bounding_radius")
    rc.height = 100
    rc.radius = 10
    rc.update_cache
    r.assert(rc.is_rounded, "Rect#radius= updates is_rounded")
    old_vx = rc.world_vertices[0][0]
    rc.x = 290
    new_vx = rc.world_vertices[0][0]
    r.assert_in_delta(old_vx + 200.0, new_vx, 0.001, "Rect#world_vertices invalidates after x= move")

    # 2. Polygon vertices= updates world_vertices and handles empty [] without crashing
    poly = Collision::Polygon.new([[-10, -10], [10, -10], [0, 10]], x: 50, y: 50)
    old_poly_wx = poly.world_vertices[1][0]
    poly.vertices = [[-30, -10], [30, -10], [0, 10]]
    new_poly_wx = poly.world_vertices[1][0]
    r.assert(new_poly_wx > old_poly_wx + 15.0, "Polygon#vertices= invalidates world_vertices (#{old_poly_wx} -> #{new_poly_wx})")
    r.assert(poly.bounding_radius > 25.0, "Polygon#vertices= triggers full geometry rebuild")

    poly_empty = Collision::Polygon.new([], x: 10, y: 20)
    r.assert_equal(0.0, poly_empty.bounding_radius, "Empty Polygon initializes cleanly")
    r.assert_equal([10.0, 20.0], poly_empty.support(1.0, 0.0), "Empty Polygon support returns center")
    r.assert_equal([0.0, 0.0], Collision.project_polygon(1.0, 0.0, []), "project_polygon handles empty array")
    r.assert_equal(false, Collision.check(poly_empty, rc), "Empty Polygon check returns false cleanly")
    r.assert_equal(nil, Collision.penetration(poly_empty, rc), "Empty Polygon penetration returns nil cleanly")

    # 3. TYPE_POINT Fast Paths in Collision.penetration
    pt = Collision::Point.new(105, 100)
    cir = Collision::Circle.new(100, 100, 10)
    hit_pc = Collision.penetration(pt, cir)
    r.assert(!hit_pc.nil?, "Point vs Circle penetration returns Hit")
    r.assert_in_delta(5.0, hit_pc.depth, 0.001, "Point vs Circle depth is 5.0")
    r.assert(hit_pc.push_x > 0.0, "Point at x=105 pushed right out of circle at x=100")

    pt_center = Collision::Point.new(100, 100)
    hit_pcc = Collision.penetration(pt_center, cir)
    r.assert(!hit_pcc.nil? && hit_pcc.depth == 10.0, "Concentric Point vs Circle penetration returns depth=radius")

    rot_rect = Collision::Rect.new(80, 90, 40, 20, radius: 4)
    hit_pr = Collision.penetration(Collision::Point.new(115, 100), rot_rect)
    r.assert(!hit_pr.nil? && hit_pr.push_x > 0.0, "Point vs Rect penetration works cleanly")

    # 4. Rounded Rect SAT corner consistency (check false => penetration nil)
    ra = Collision::Rect.new(-20, -20, 40, 40, radius: 18)
    rb = Collision::Rect.new(13, 13, 40, 40, radius: 18)
    # Distance between core corner (2, 2) and (31, 31) = sqrt(29^2 + 29^2) ~= 41.0 > 18 + 18 = 36
    r.assert_equal(false, Collision.check(ra, rb), "Rounded corners separated diagonally do not collide in check")
    r.assert_equal(nil, Collision.penetration(ra, rb), "Rounded corners separated diagonally also return nil in penetration")

    # 5. check_all / penetration_all: self-collision & vanished? consistency (direct + SAP)
    objs = Array.new(12) do |i|
      s = Sprite.new(100, 100)
      s.set_collider(:circle, radius: 15)
      s
    end
    # Direct path (< 64):
    direct_pairs = Collision.check_all(objs[0..2], objs[0..2])
    r.assert(direct_pairs.none? { |a, b| a.equal?(b) }, "Direct check_all skips self-pairs even in two-group call")
    direct_pen = Collision.penetration_all(objs[0..2], objs[0..2])
    r.assert(direct_pen.none? { |a, b, _| a.equal?(b) }, "Direct penetration_all skips self-pairs")

    # SAP path (>= 64):
    objs[0].vanish
    sap_pairs = Collision.check_all(objs, objs)
    r.assert(sap_pairs.none? { |a, b| a.equal?(b) || a.equal?(objs[0]) || b.equal?(objs[0]) }, "SAP check_all skips self-pairs and vanished items")
    sap_pen = Collision.penetration_all(objs, objs)
    r.assert(sap_pen.none? { |a, b, _| a.equal?(b) || a.equal?(objs[0]) || b.equal?(objs[0]) }, "SAP penetration_all skips self-pairs and vanished items")

    # 6. SpatialWorkspace deduplication, boundary > cs * 0.5, and Rect#radius safety
    large_a = Sprite.new(50, 50)
    large_a.set_collider(:circle, radius: 100)
    large_b = Sprite.new(120, 120)
    large_b.set_collider(:circle, radius: 100)
    mid_c = Sprite.new(63, 50)
    mid_c.set_collider(:circle, radius: 36) # > 64 * 0.5
    mid_d = Sprite.new(130, 50)
    mid_d.set_collider(:circle, radius: 36) # boundary cross (dist=67 < 36+36=72)
    pair_counts = Hash.new(0)
    Collision.each_pair_spatial([large_a, large_b, mid_c, mid_d], cell_size: 64.0) do |p1, p2|
      k = p1.object_id < p2.object_id ? [p1.object_id, p2.object_id] : [p2.object_id, p1.object_id]
      pair_counts[k] += 1
    end
    key_ab = large_a.object_id < large_b.object_id ? [large_a.object_id, large_b.object_id] : [large_b.object_id, large_a.object_id]
    key_cd = mid_c.object_id < mid_d.object_id ? [mid_c.object_id, mid_d.object_id] : [mid_d.object_id, mid_c.object_id]
    r.assert_equal(1, pair_counts[key_ab], "SpatialWorkspace yields large multi-cell pair exactly once")
    r.assert_equal(1, pair_counts[key_cd], "SpatialWorkspace catches boundary-crossing pair with r > cs * 0.5")

    # Large rounded Rect placed far right of a small circle (center distance 140, radius=4, half_w=150)
    wide_rect = Collision::Rect.new(-50, 90, 300, 20, radius: 4)
    small_pt_c = Collision::Circle.new(240, 100, 5)
    found_wide = false
    Collision.each_pair_spatial([wide_rect, small_pt_c], cell_size: 64.0) do |p1, p2|
      found_wide = true if (p1.equal?(wide_rect) && p2.equal?(small_pt_c)) || (p2.equal?(wide_rect) && p1.equal?(small_pt_c))
    end
    r.assert(found_wide, "SpatialWorkspace uses bounding_radius (not corner radius) for Collision::Rect")

    # 7. Rounded Rect SAT core-corner axes expose m00..m11 without NoMethodError
    rounded_obs = Collision::Rect.new(40, 88, 120, 24, angle: 15.0, radius: 4.0)
    box_item    = Collision::Rect.new(96, 74, 28, 28, angle: 30.0)
    coin_item   = Collision::Circle.new(120, 84, 16)
    hit_box = Collision.penetration(box_item, rounded_obs)
    hit_coin = Collision.penetration(coin_item, rounded_obs)
    r.assert(hit_box && hit_box.depth > 0.0, "Collision.penetration works for Rect vs rotated rounded Rect")
    r.assert(hit_coin && hit_coin.depth > 0.0, "Collision.penetration works for Circle vs rotated rounded Rect")

    # 8. Polymorphic Shape#collider/collide?/penetration, Tilemap#vanished?, and custom target protocol
    poly_c = Collision::Circle.new(100, 100, 15)
    poly_c.x = 120
    r.assert(!poly_c.dirty? && (poly_c.center_x - 120.0).abs < 0.001, "Circle#x= updates center immediately without dirty flag")
    r.assert(poly_c.collider.equal?(poly_c), "Shape#collider returns self")
    poly_r = Collision::Rect.new(10, 20, 30, 40)
    poly_r.x = 50
    r.assert(poly_r.dirty?, "Rect becomes dirty after x= update")
    r.assert(!poly_r.collider.dirty? && (poly_r.center_x - 65.0).abs < 0.001, "Rect#collider updates dirty cache")

    other_c = Collision::Circle.new(135, 100, 10)
    r.assert_equal(true, poly_c.collide?(other_c), "Shape#collide?(Shape) detects collision")
    hit_ss = poly_c.penetration(other_c)
    r.assert(hit_ss && hit_ss.push_x < 0.0, "Shape#penetration(Shape) pushes self away from other (push_x=#{hit_ss&.push_x})")

    sp_target = Sprite.new(200, 100)
    sp_target.set_collider(:rect, width: 20, height: 20)
    probe_shape = Collision::Circle.new(186, 100, 10)
    r.assert_equal(true, probe_shape.collide?(sp_target), "Shape#collide?(Sprite) detects Sprite collider")
    hit_shp_sp = probe_shape.penetration(sp_target)
    r.assert(hit_shp_sp && hit_shp_sp.push_x < 0.0, "Shape#penetration(Sprite) detects collider and pushes Shape away")

    tm_poly = Tilemap.new([], tile_width: 16, tile_height: 16)
    tm_poly.add_layer(:walls, [[1, nil], [nil, nil]], solid: true)
    r.assert_equal(false, tm_poly.vanished?, "Tilemap#vanished? returns false")
    tm_probe = Collision::Circle.new(8, 8, 5)
    r.assert_equal(true, tm_poly.collide?(tm_probe), "Tilemap#collide?(Shape) detects solid tile")

    tm_sp_part = Sprite.new(8, 8)
    tm_sp_part.set_collider(:circle, radius: 5)
    r.assert_equal(true, tm_poly.collide?(tm_sp_part), "Tilemap#collide?(Sprite) detects Sprite collider")

    custom_klass = Class.new do
      def initialize(x, y, rad, vanish = false)
        @shape = Collision::Circle.new(x, y, rad)
        @vanished = vanish
      end
      def collider; @shape; end
      def vanished?; @vanished; end
      def collide?(other)
        return false if @vanished || other.nil? || other.vanished?
        col_b = other.collider
        col_b ? Collision.check(@shape, col_b) : false
      end
      def penetration(other)
        return nil if @vanished || other.nil? || other.vanished?
        col_b = other.collider
        col_b ? Collision.penetration(@shape, col_b) : nil
      end
    end

    cust_a = custom_klass.new(300, 100, 15)
    cust_b = custom_klass.new(315, 100, 15)
    cust_sp = Sprite.new(310, 100)
    cust_sp.set_collider(:circle, radius: 10)
    cust_tm_obj = custom_klass.new(8, 8, 5)

    r.assert_equal(true, Collision.check(cust_a, cust_b), "Collision.check accepts custom objects with collider")
    r.assert(Collision.penetration(cust_a, cust_b)&.push_x.to_f < 0.0, "Collision.penetration accepts custom objects with collider")
    r.assert_equal(true, cust_sp.collide?(cust_a), "Sprite#collide? accepts custom object with vanished? and collider")
    r.assert_equal(true, tm_poly.collide?(cust_tm_obj), "Tilemap#collide? accepts custom object with collider")
    r.assert_equal(1, Collision.check_all([cust_a], [cust_b]).length, "Collision.check_all works with custom objects")
    r.assert_equal(1, Collision.penetration_all([cust_a], [cust_b]).length, "Collision.penetration_all works with custom objects")
    r.assert_equal(1, Collision.check_spatial([cust_a, cust_b]).length, "Collision.check_spatial works with custom objects")

    r.summary
  end

  def self.test_physics_bugs
    r = Runner.new("Physics Bugs")

    # 1. resolve_static side wall hit does NOT mis-trigger is_overhang -> bottom/top clamp corner
    wall = Collision::Rect.new(190, 0, 20, 200) # x: 190..210, y: 0..200
    box = PhysicsSprite.new(182, 100)
    box.set_collider(:rect, width: 20, height: 20)
    box.vx = 5.0
    box.vy = 0.0
    hit_wall = Collision.penetration(box.collider, wall)
    res_wall = Physics.resolve_static(hit_wall, box, wall)
    r.assert(!res_wall.nil? && res_wall.omega.abs < 0.1, "Horizontal hit against vertical wall should not spin box from overhang misfire (omega=#{res_wall&.omega})")

    # 2. resolve_static Polygon on floor does NOT snap angle by % 90.0
    floor = Collision::Rect.new(-100, 190, 400, 20)
    tri = PhysicsSprite.new(100, 185)
    tri.set_collider(:polygon, vertices: [[-20, 10], [20, 10], [0, -20]])
    tri.angle = 8.0
    tri.vy = 0.2
    hit_tri = Collision.penetration(tri.collider, floor)
    res_tri = Physics.resolve_static(hit_tri, tri, floor)
    r.assert_in_delta(0.0, res_tri.d_angle, 0.0001, "Polygon in resolve_static must not get forced into % 90 angle snap")

    # 3. resolve resting velocity deadzone respects heavy vs static/light masses (not equal 0.5 average)
    heavy = PhysicsSprite.new(100, 100)
    heavy.set_collider(:circle, radius: 20)
    heavy.mass = 1000.0
    heavy.vx = 0.0
    heavy.vy = 0.0
    light = PhysicsSprite.new(125, 100)
    light.set_collider(:circle, radius: 20)
    light.mass = 1.0
    light.vx = 0.08
    light.vy = 0.0
    pair_hit = Collision.penetration(heavy.collider, light.collider)
    pair_res = Physics.resolve(pair_hit, heavy, light)
    r.assert(pair_res.a.vx.abs < 0.005, "Resting snap must not drag heavy 1000kg body to half speed (#{pair_res.a.vx})")

    # 4. constrain_weld must NOT mutate a static body's velocity/omega/position
    anchor = PhysicsSprite.new(100, 100)
    anchor.mass = 0.0 # static
    anchor.vx = 0.0
    anchor.vy = 0.0
    anchor.omega = 0.0
    arm = PhysicsSprite.new(160, 120)
    arm.mass = 2.0
    arm.vx = 10.0
    arm.vy = -5.0
    arm.omega = 45.0
    Physics.constrain_weld(anchor, arm, offset: [50, 0], angle: 0, stiffness: 0.5)
    r.assert_equal(0.0, anchor.vx, "constrain_weld preserves static anchor vx")
    r.assert_equal(0.0, anchor.vy, "constrain_weld preserves static anchor vy")
    r.assert_equal(0.0, anchor.omega, "constrain_weld preserves static anchor omega")
    r.assert(!arm.vx.nan? && !arm.vy.nan?, "constrain_weld with static anchor produces finite velocities")

    # 5. constrain_distance separates coincident bodies (dist == 0) when min/length > 0
    d1 = PhysicsSprite.new(50, 50)
    d1.mass = 1.0
    d2 = PhysicsSprite.new(50, 50)
    d2.mass = 1.0
    ok_dist = Physics.constrain_distance(d1, d2, length: 40.0)
    r.assert(ok_dist == true, "constrain_distance returns true on coincident centers when target length > 0")
    sep = Math.hypot(d2.x - d1.x, d2.y - d1.y)
    r.assert_in_delta(40.0, sep, 0.01, "constrain_distance separates coincident centers to target length 40")

    r.summary
  end

  def self.test_input_bugs
    r = Runner.new("Input Bugs")

    # 1. consume_mouse! suppresses mouse_pressed?/mouse_push?/mouse_release? in PC mouse mode until next frame
    Input.__begin_frame
    with_stubbed_singleton_method(Native::Input, :mouse_pressed?, ->(_b) { true }) do
      with_stubbed_singleton_method(Native::Input, :mouse_push?, ->(_b) { true }) do
        with_stubbed_singleton_method(Native::Input, :mouse_release?, ->(_b) { true }) do
          r.assert_equal(true, Input.mouse_push?(:left), "Before consume_mouse!, mouse_push? is true")
          Input.consume_mouse!
          r.assert_equal(false, Input.mouse_pressed?(:left), "After consume_mouse!, mouse_pressed? is false in same frame")
          r.assert_equal(false, Input.mouse_push?(:left), "After consume_mouse!, mouse_push? is false in same frame")
          r.assert_equal(false, Input.mouse_release?(:left), "After consume_mouse!, mouse_release? is false in same frame")

          Input.__begin_frame
          r.assert_equal(true, Input.mouse_pressed?(:left), "Next __begin_frame resets mouse_consumed")
        end
      end
    end

    # 2. Duplicate DOWN event with same touch ID finishes previous Touch object
    Input.cancel_touches
    ev_type = 0
    events = [[7, 0, 10.0, 20.0]] # first DOWN id=7
    with_stubbed_singleton_method(Native::Input, :touch_event_count, -> { events.length }) do
      with_stubbed_singleton_method(Native::Input, :touch_event_id, ->(i) { events[i][0] }) do
        with_stubbed_singleton_method(Native::Input, :touch_event_type, ->(i) { events[i][1] }) do
          with_stubbed_singleton_method(Native::Input, :touch_event_x, ->(i) { events[i][2] }) do
            with_stubbed_singleton_method(Native::Input, :touch_event_y, ->(i) { events[i][3] }) do
              with_stubbed_singleton_method(Native::Input, :touch_clear_events, -> { events.clear }) do
                Input.__begin_frame
                first_t = Input.touch(7)
                r.assert(first_t && first_t.active?, "First touch DOWN creates active Touch")
                events << [7, 0, 30.0, 40.0] # second DOWN id=7 without UP
                Input.__begin_frame
                second_t = Input.touch(7)
                r.assert(!first_t.equal?(second_t), "Duplicate DOWN replaces active touch")
                r.assert_equal(false, first_t.active?, "Previous Touch finished on duplicate DOWN")
              end
            end
          end
        end
      end
    end
    Input.cancel_touches

    # 3. Analog axis edge detection per action/threshold & multi-gamepad (id >= 1)
    Input.define_action(:test_walk, axes: [[:lx, :positive, 0.2, 0.1]])
    Input.define_action(:test_dash, axes: [[:lx, :positive, 0.8, 0.1]])
    pad_vals = { [0, :lx] => 0.0, [1, :lx] => 0.0 }

    with_stubbed_singleton_method(Input, :gamepad_axis, ->(ax, pid = 0) { pad_vals[[pid.to_i, ax]] || 0.0 }) do
      # Reset prev state
      Input.__begin_frame
      Input.__update_step

      # Frame 1: P1 pushes walk (0.5 >= 0.2), not dash (< 0.8); P2 pushes walk too (0.6 >= 0.2)
      Input.__begin_frame
      pad_vals[[0, :lx]] = 0.5
      pad_vals[[1, :lx]] = 0.6
      r.assert_equal(true, Input.action_push?(:test_walk, 0), "Frame 1: P1 :test_walk push")
      r.assert_equal(false, Input.action_push?(:test_dash, 0), "Frame 1: P1 :test_dash not yet pushed")
      r.assert_equal(true, Input.action_push?(:test_walk, 1), "Frame 1: P2 (id=1) :test_walk push")
      Input.__update_step

      # Frame 2: P1 goes to 0.9 (walk stays held, NOT push; dash pushes!), P2 stays 0.6 (must NOT re-trigger push!)
      Input.__begin_frame
      pad_vals[[0, :lx]] = 0.9
      r.assert_equal(false, Input.action_push?(:test_walk, 0), "Frame 2: P1 :test_walk held does not re-trigger push despite :test_dash sharing axis")
      r.assert_equal(true, Input.action_push?(:test_dash, 0), "Frame 2: P1 :test_dash pushes at 0.9")
      r.assert_equal(false, Input.action_push?(:test_walk, 1), "Frame 2: P2 (id=1) held does not re-trigger push")
      Input.__update_step

      # Frame 3: P2 releases to 0.0 -> P2 release? must be true!
      Input.__begin_frame
      pad_vals[[1, :lx]] = 0.0
      r.assert_equal(true, Input.action_release?(:test_walk, 1), "Frame 3: P2 (id=1) release detected")
      Input.__update_step
    end
    Input.clear_action(:test_walk)
    Input.clear_action(:test_dash)

    # 3b. Input.define_action(replace:), gamepad_button_repeat?, action_repeat?
    Input.define_action(:test_redef, keys: [:a], gamepad: [:a])
    Input.define_action(:test_redef, keys: [:b])
    r.assert_equal(2, Input.actions[:test_redef][:keys].length, "define_action defaults to replace: false (appends)")
    Input.define_action(:test_redef, keys: [:c], replace: true)
    r.assert_equal([Input.resolve_key(:c)], Input.actions[:test_redef][:keys], "define_action(replace: true) replaces keys")
    r.assert_equal([], Input.actions[:test_redef][:gamepad], "define_action(replace: true) clears old gamepad bindings")

    key_state = {}
    gp_btn_state = {}
    ax_state = { [0, :lx] => 0.0 }
    Input.define_action(:test_rep_act, keys: [:k], gamepad: [:x], axes: [[:lx, :positive, 0.5, 0.2]])
    with_stubbed_singleton_method(Native::Input, :key_pressed?, ->(code) { !!key_state[code] }) do
      with_stubbed_singleton_method(Native::Input, :gamepad_button_pressed?, ->(pid, bcode) { !!gp_btn_state[[pid, bcode]] }) do
        with_stubbed_singleton_method(Input, :gamepad_axis, ->(ax, pid = 0) { ax_state[[pid.to_i, ax]] || 0.0 }) do
          Input.__begin_frame
          Input.__update_step

          a_code = Input.resolve_gamepad_button(:a)
          # Frame 1..8: hold gamepad :a on id=0, delay: 4, interval: 2 -> true at 1, 5, 7
          seq_gp = []
          seq_act = []
          k_code = Input.resolve_key(:k)
          gp_btn_state[[0, a_code]] = true
          gp_btn_state[[1, a_code]] = false
          key_state[k_code] = true

          (1..8).each do |fr|
            Input.__begin_frame
            # id=1 starts on frame 3
            gp_btn_state[[1, a_code]] = true if fr == 3
            seq_gp << Input.gamepad_button_repeat?(:a, 0, delay: 4, interval: 2)
            seq_act << Input.action_repeat?(:test_rep_act, 0, delay: 4, interval: 2)
            if fr == 3
              r.assert_equal(true, Input.gamepad_button_repeat?(:a, 1, delay: 4, interval: 2), "gamepad_button_repeat? tracks id=1 independently on press frame")
            elsif fr == 4
              r.assert_equal(false, Input.gamepad_button_repeat?(:a, 1, delay: 4, interval: 2), "gamepad_button_repeat? id=1 waits delay independently")
            end
            Input.__update_step
          end
          r.assert_equal([true, false, false, false, true, false, true, false], seq_gp, "gamepad_button_repeat?(delay: 4, interval: 2) fires at frames 1, 5, 7")
          r.assert_equal([true, false, false, false, true, false, true, false], seq_act, "action_repeat?(delay: 4, interval: 2) fires at frames 1, 5, 7")

          # Release resets hold count
          gp_btn_state[[0, a_code]] = false
          gp_btn_state[[1, a_code]] = false
          key_state[k_code] = false
          Input.__begin_frame
          r.assert_equal(false, Input.gamepad_button_repeat?(:a, 0, delay: 4, interval: 2), "gamepad_button_repeat? is false when released")
          r.assert_equal(false, Input.action_repeat?(:test_rep_act, 0, delay: 4, interval: 2), "action_repeat? is false when released")
          Input.__update_step

          # Pressing again immediately triggers frame 1 again & consume_keyboard! blocks keyboard-sourced action_repeat?
          key_state[k_code] = true
          Input.__begin_frame
          Input.consume_keyboard!
          r.assert_equal(false, Input.action_repeat?(:test_rep_act, 0, delay: 4, interval: 2), "consume_keyboard! suppresses keyboard action_repeat?")
          Input.__update_step
          key_state[k_code] = false
          Input.__begin_frame
          Input.__update_step

          # Analog axis repeat & clear_action / replace: true reset
          ax_state[[0, :lx]] = 0.8
          Input.__begin_frame
          r.assert_equal(true, Input.action_repeat?(:test_rep_act, 0, delay: 3, interval: 2), "action_repeat? fires on analog axis push")
          Input.__update_step
          Input.__begin_frame
          r.assert_equal(false, Input.action_repeat?(:test_rep_act, 0, delay: 3, interval: 2), "action_repeat? waits delay on held analog axis")
          Input.__update_step

          Input.define_action(:test_rep_act, axes: [[:lx, :positive, 0.5, 0.2]], replace: true)
          Input.__begin_frame
          r.assert_equal(true, Input.action_repeat?(:test_rep_act, 0, delay: 3, interval: 2), "define_action(replace: true) resets action hold count")
          Input.__update_step
        end
      end
    end
    Input.clear_action(:test_redef)
    Input.clear_action(:test_rep_act)

    # 6. API Cleanups: Hit, ALIGN_MAP, spatial bounds removal, Input *_down? / ArgumentError / vector(id), Physics anchors/constrain_mouse/Sprite, Color
    hit_obj = Collision::Hit.new(5.0, 1.0, 0.0, 5.0, 0.0, 100.0, 200.0)
    r.assert(!hit_obj.respond_to?(:overlap_x) && !hit_obj.respond_to?(:overlap_y) && !hit_obj.respond_to?(:impact), "Hit removes overlap_x/overlap_y/impact")
    r.assert_in_delta(5.0, hit_obj.push_x, 0.001, "Hit#push_x stores MTV x")
    r.assert_in_delta(-5.0, hit_obj.push_b_x, 0.001, "Hit#push_b_x negates push_x")
    flipped_hit = hit_obj.flipped
    r.assert_in_delta(-5.0, flipped_hit.push_x, 0.001, "Hit#flipped negates push_x")

    r.assert_equal(9, Collision::ALIGN_MAP.size, "Collision::ALIGN_MAP has only 9 canonical alignments")
    r.assert(!Collision::ALIGN_MAP.key?(:north) && !Collision::ALIGN_MAP.key?(:west), "Collision::ALIGN_MAP removes compass aliases")

    bounds_rejected = false
    begin
      Collision.each_pair_spatial([], cell_size: 64.0, bounds: [0, 0, 100, 100]) { }
    rescue ArgumentError
      bounds_rejected = true
    end
    r.assert(bounds_rejected, "Collision.each_pair_spatial removes unused bounds: keyword")

    r.assert(!Input.respond_to?(:key_down?) && !Input.respond_to?(:mouse_down?) && !Input.respond_to?(:gamepad_button_down?) && !Input.respond_to?(:action_down?), "Input removes *_down? aliases")
    [
      [:resolve_key, :nonexistent_key_xyz],
      [:resolve_mouse, :nonexistent_mouse_xyz],
      [:resolve_gamepad_button, :nonexistent_btn_xyz],
      [:resolve_gamepad_axis, :nonexistent_axis_xyz]
    ].each do |meth, bad_arg|
      raised = false
      begin
        Input.public_send(meth, bad_arg)
      rescue ArgumentError
        raised = true
      end
      r.assert(raised, "Input.#{meth}(#{bad_arg.inspect}) raises ArgumentError instead of silent 0 fallback")
    end
    r.assert_equal(65, Input.resolve_key(65), "Input.resolve_key still accepts Integer keycodes")
    r.assert_equal([0.0, 0.0], Input.vector(:left, :right, :up, :down, 0), "Input.vector accepts positional id")

    r.assert(!Physics.respond_to?(:constrain_mouse) && !Physics.const_defined?(:Sprite, false), "Physics removes constrain_mouse and Physics::Sprite")
    r.assert(!PhysicsSprite.instance_methods.include?(:constrain_mouse), "PhysicsSprite removes constrain_mouse")
    pa = PhysicsSprite.new(0, 0)
    pb = PhysicsSprite.new(20, 0)
    pa.constrain_pin(pb, offset_a: [0, 0], offset_b: [0, 0])
    pa.constrain_distance(pb, length: 20.0, offset_a: [0, 0], offset_b: [0, 0])
    r.assert(true, "PhysicsSprite#constrain_pin/constrain_distance accept offset_a:/offset_b:")

    r.assert(!Color.respond_to?(:rgba_f), "Color removes rgba_f duplicate alias")

    r.summary
  end

  def self.test_ui_interaction_bugs
    r = Runner.new("UI Interaction Bugs")

    mx = 0.0
    my = 0.0
    m_down = false
    m_push = false
    m_rel = false

    with_stubbed_singleton_method(Native::Input, :mouse_x, -> { mx }) do
      with_stubbed_singleton_method(Native::Input, :mouse_y, -> { my }) do
        with_stubbed_singleton_method(Native::Input, :mouse_pressed?, ->(b) { b == 0 && m_down }) do
          with_stubbed_singleton_method(Native::Input, :mouse_push?, ->(b) { b == 0 && m_push }) do
            with_stubbed_singleton_method(Native::Input, :mouse_release?, ->(b) { b == 0 && m_rel }) do
              stage = UI::Stage.new
              cb = nil
              sl = nil
              btn = nil
              p0 = nil
              p1 = nil
              p2 = nil
              tabs = nil
              outside_pressed = nil

              stage.window("Test", 20, 20, width: 420, height: 540, padding: 12, gap: 8) do |w|
                tabs = w.tabs(["General", "Audio", "Tween"], 0, height: 34)
                p0 = w.vbox(gap: 8, flex: 1) { |b| cb = b.checkbox("Check", false) }
                p1 = w.vbox(gap: 8, flex: 1) { |b| b.visible = false; sl = b.slider("BGM", 50.0, 0.0, 100.0, step: 1.0) }
                p2 = w.vbox(gap: 8, flex: 1) do |b|
                  b.visible = false
                  btn = b.button("Bounce", height: 38)
                  btn.on_click do
                    btn.scale = 0.85
                    btn.tween.to(27, scale: 1.0, ease: :elastic_out)
                  end
                end
                tabs.on_change { |idx| p0.visible = (idx == 0); p1.visible = (idx == 1); p2.visible = (idx == 2) }
              end

              step_frame = lambda do |px, py, down, push, rel|
                mx = px
                my = py
                m_down = down
                m_push = push
                m_rel = rel
                Input.__begin_frame
                UI.begin_frame
                stage.update
                outside_pressed = Input.mouse_pressed?(:left)
                UI.end_frame
                Input.__update_step
              end

              # If earlier tests activated touch emulation, move virtual hardware mouse past the guard window
              12.times do |i|
                mx = i * 5.0
                Input.__begin_frame
                Input.__update_step
              end
              # Frame 1: initial layout
              step_frame.call(0.0, 0.0, false, false, false)

              # 1. Checkbox click across push/release frames (must survive stage.update & consume mouse)
              cx = cb.screen_left + 12.0
              cy = cb.screen_top + 12.0
              step_frame.call(cx, cy, true, true, false)
              r.assert_equal(false, outside_pressed, "UI press consumes mouse for game code in the same frame")
              r.assert(stage.active_widget.equal?(cb), "stage keeps active_widget pressed after consume_mouse! (got=#{stage.active_widget.class})")
              r.assert_equal(true, cb.pressed?, "Checkbox stays pressed until release")

              step_frame.call(cx, cy, false, false, true)
              r.assert_equal(true, cb.checked?, "Checkbox toggles checked state on click release")
              r.assert_equal(nil, stage.active_widget, "stage.active_widget clears on release")

              # 2. Switch to hidden Slider tab & drag Slider across multiple frames
              tx1 = tabs.screen_left + tabs.screen_width * 0.5
              ty = tabs.screen_top + 15.0
              step_frame.call(tx1, ty, true, true, false)
              step_frame.call(tx1, ty, false, false, true)
              r.assert_equal(1, tabs.selected_index, "Tabs switches to Audio tab")
              r.assert_equal(true, p1.visible, "Audio tab container becomes visible")
              r.assert(p1.screen_width > 200.0 && p1.screen_height > 200.0, "Previously hidden tab lays out to flex: 1 bounds")

              sx = sl.screen_left + sl.screen_width * 0.5
              sy = sl.screen_top + sl.screen_height - 10.0
              step_frame.call(sx, sy, true, true, false)
              v_start = sl.value
              r.assert(stage.active_widget.equal?(sl), "Slider retains drag capture after initial press frame (got=#{stage.active_widget.class})")
              step_frame.call(sx + 60.0, sy, true, false, false)
              v_drag = sl.value
              step_frame.call(sx + 60.0, sy, false, false, true)
              r.assert(v_drag > v_start, "Slider drags smoothly across held frames (start=#{v_start}, drag=#{v_drag})")

              # 3. Switch to Tween tab & click animated Button
              tx2 = tabs.screen_left + tabs.screen_width * 0.85
              step_frame.call(tx2, ty, true, true, false)
              step_frame.call(tx2, ty, false, false, true)
              bx = btn.screen_left + btn.screen_width * 0.5
              by = btn.screen_top + btn.screen_height * 0.5
              step_frame.call(bx, by, true, true, false)
              step_frame.call(bx, by, false, false, true)
              s0 = btn.scale
              3.times { step_frame.call(bx, by, false, false, false) }
              r.assert(btn.scale > s0, "Tween-animated button triggers on_click and animates scale (#{s0} -> #{btn.scale})")

              # 4. Stage clears stale active_widget on next update after missed release frame
              tx0 = tabs.screen_left + 20.0
              step_frame.call(tx0, ty, true, true, false)
              step_frame.call(tx0, ty, false, false, true)
              step_frame.call(cb.screen_left + 12.0, cb.screen_top + 12.0, true, true, false)
              r.assert(stage.active_widget.equal?(cb), "Checkbox active before un-updated release (got=#{stage.active_widget.class})")
              m_down = false
              m_push = false
              m_rel = true
              Input.__begin_frame
              UI.begin_frame
              UI.end_frame
              Input.__update_step
              step_frame.call(cb.screen_left + 12.0, cb.screen_top + 12.0, false, false, false)
              r.assert_equal(nil, stage.active_widget, "Stage clears stale active_widget when physical mouse is no longer pressed")
              r.assert_equal(false, cb.pressed?, "Checkbox clears pressed state when stale active_widget is released")
            end
          end
        end
      end
    end

    r.summary
  end

  def self.test_misc_core_bugs
    r = Runner.new("Misc Core Bugs")

    # 1. Color.hex String-only & integer/float API removal
    c_hex = Color.hex("#11223344")
    r.assert_equal([0x11, 0x22, 0x33, 0x44], c_hex.to_a, "Color.hex(\"#11223344\") decodes RGBA")
    r.assert_equal([255, 128, 0, 128], Color.hex("#FF8000", 128).to_a, "Color.hex(\"#FF8000\", 128) sets alpha")
    r.assert(!Color.respond_to?(:from_floats), "Color.from_floats is removed")
    r.assert(!Color.instance_methods.include?(:to_i), "Color#to_i is removed")
    hex_int_err = false
    begin
      Color.hex(0x11223344)
    rescue ArgumentError
      hex_int_err = true
    end
    r.assert(hex_int_err, "Color.hex(Integer) raises ArgumentError")
    norm_int_err = false
    begin
      Backend.normalize_color(0x11223344)
    rescue ArgumentError
      norm_int_err = true
    end
    r.assert(norm_int_err, "Backend.normalize_color(Integer) raises ArgumentError")

    # 2. Easing boundary exactness & Tween :color + zero-duration loop safety + removed globals/alias
    r.assert_in_delta(0.0, Easing.calc(:elastic_out, 0.0), 1e-6, "Easing :elastic_out at t=0.0")
    r.assert_in_delta(1.0, Easing.calc(:elastic_out, 1.0), 1e-6, "Easing :elastic_out at t=1.0")
    r.assert(!Tween.instance_methods.include?(:kill), "Tween#kill compatibility alias removed")
    r.assert(!Tween.respond_to?(:to) && !Tween.respond_to?(:kill) && !Tween.respond_to?(:clear) && !Tween.respond_to?(:count) && !Tween.respond_to?(:__update_step), "Global Tween manager methods removed")

    tween_target = Struct.new(:x, :color).new(0.0, [0, 100, 200, 0])
    tw1 = Tween.new(tween_target).to(60, color: [100, 200, 0, 255])
    tw1.update(30)
    r.assert_in_delta(50.0, tween_target.color[0].to_f, 1.0, "Tween :color interpolates R in 0..255")
    r.assert_in_delta(127.5, tween_target.color[3].to_f, 1.5, "Tween :color interpolates alpha in 0..255")
    tw1.stop

    zero_target = Struct.new(:x).new(0.0)
    tw2 = Tween.new(zero_target).to(0.0, x: 42.0).repeat(3)
    tw2.update
    r.assert_in_delta(42.0, zero_target.x, 0.01, "Tween zero-duration loop completes cleanly without hang")
    tw2.stop

    # 3. Bone IK degenerate lengths & negative scale & empty FABRIK
    u_deg, l_deg = Bone.calc_two_bone(0.0, 0.0, 50.0, 0.0, 0.0, 20.0)
    r.assert(u_deg.finite? && l_deg.finite?, "Bone.calc_two_bone handles zero bone length cleanly")
    r.assert_equal([], Bone.solve_fabrik([], 10.0, 10.0), "Bone.solve_fabrik([]) returns [] safely")
    b1 = Bone.new(0, 0, length: 30.0, scale_x: -1.0)
    b2 = Bone.new(30, 0, length: 30.0, parent: b1)
    b_res = Bone.solve_two_bone(b1, b2, 20.0, 20.0)
    r.assert(b_res[0].finite? && b_res[1].finite?, "Bone.solve_two_bone handles negative world_scale_x cleanly")
    px, py, pang = Bone.calc_pelvis(0.0, -50.0, 10.0, 0.0, 10.0, 0.0)
    r.assert(px.finite? && py.finite? && pang.finite?, "Bone.calc_pelvis handles overlapping foot X cleanly")

    # 4. Camera near-zero zoom guard & invalid target safety
    cam0 = Camera.new(zoom: 0.0, target: Object.new)
    r.assert(cam0.zoom.abs >= 0.0001, "Camera.new guards near-zero zoom (got=#{cam0.zoom})")
    cam0.zoom = 0.0
    r.assert(cam0.zoom.abs >= 0.0001, "Camera#zoom= guards near-zero zoom")
    cam0.update(1.0 / 60.0)
    r.assert(cam0.x.finite? && cam0.y.finite?, "Camera#update ignores invalid target without crashing")

    # 5. VirtualPad zero radius, smooth deadzone rescaling, Button consuming touch
    pad = VirtualPad.new
    btn = pad.add_button(:jump, x: 100.0, y: 100.0, radius: 30.0, hit_radius: 50.0)
    stk = VirtualPad::Stick.new(zone: :full, radius: 80.0, deadzone: 20.0)
    stk_zero = VirtualPad::Stick.new(zone: :full, radius: 0.0, deadzone: 10.0)

    Input.cancel_touches
    Native::Input.push_touch(101, 0, 100.0, 100.0)
    Input.__begin_frame
    Input.__update_step
    touches = Input.touches
    with_stubbed_singleton_method(Window, :width, -> { 800 }) do
      with_stubbed_singleton_method(Window, :height, -> { 600 }) do
        with_stubbed_singleton_method(Input, :inject_action, ->(*_a) {}) do
          pad.update
          stk.update(touches, 800.0, 600.0)
          stk_zero.update(touches, 800.0, 600.0)
        end
      end
    end
    r.assert_equal(true, btn.pressed, "VirtualPad::Button captures touch inside hit_radius")
    r.assert_equal(true, touches[0].consumed?, "VirtualPad::Button marks captured touch as consumed")
    r.assert_equal(false, stk.active?, "VirtualPad::Stick ignores touch already consumed by Button")
    r.assert(stk_zero.vx.finite? && stk_zero.vy.finite?, "VirtualPad::Stick with radius=0 produces finite output")
    Native::Input.push_touch(101, 2, 100.0, 100.0)
    Input.__begin_frame
    Input.__update_step

    # Deadzone rescaling check just outside deadzone (dist=26 in deadzone=20, max_r=80 -> scaled=0.1)
    Native::Input.push_touch(102, 0, 200.0, 200.0)
    Input.__begin_frame
    Input.__update_step
    stk.update(Input.touches, 800.0, 600.0)
    Native::Input.push_touch(102, 1, 226.0, 200.0)
    Input.__begin_frame
    Input.__update_step
    stk.update(Input.touches, 800.0, 600.0)
    r.assert_in_delta(0.1, stk.vx, 0.02, "VirtualPad::Stick rescales output smoothly past deadzone")
    Native::Input.push_touch(102, 2, 226.0, 200.0)
    Input.__begin_frame
    Input.__update_step
    Input.cancel_touches

    # 6. Profiler nested measure & reset
    Profiler.reset
    val = Profiler.measure(:update) { Profiler.measure(:physics) { 123 } }
    r.assert_equal(123, val, "Profiler.measure returns block result")
    Profiler.end_frame
    r.assert(!Profiler.history.empty?, "Profiler records frame history")
    Profiler.reset
    r.assert_equal([], Profiler.history, "Profiler.reset clears history")
    r.assert_equal(0, Profiler.instance_variable_get(:@frame_count), "Profiler.reset clears frame_count")

    # 7. API cleanup checks (no compatibility aliases)
    r.assert(!Audio.respond_to?(:bus_volume=), "Audio.bus_volume= removed")
    r.assert(!Shaders.const_defined?(:DEFAULT_QUAD_VERTEX, false), "Shaders::DEFAULT_QUAD_VERTEX alias removed")
    r.assert(!Native.const_defined?(:Shader, false), "Native::Shader alias removed")
    r.assert(!Native::Sound.instance_methods(false).include?(:time), "Native::Sound#time alias removed")
    r.assert(!Native::Image.instance_methods(false).include?(:dup), "Native::Image#dup alias removed")

    # 8. Retained UI fixes (Stage, Panel, Dropdown, Slider step, Theme)
    fixed_stage = UI::Stage.new(width: 500, height: 300)
    fixed_stage.update
    r.assert_equal(500.0, fixed_stage.width, "UI::Stage keeps explicit width on update")
    r.assert_equal(300.0, fixed_stage.height, "UI::Stage keeps explicit height on update")

    pan = UI::Panel.new(width: 200, height: 150, radius: 14, title: "Title")
    r.assert_in_delta(14.0, pan.radius, 0.01, "UI::Panel preserves radius kwarg")
    r.assert(pan.top_padding > pan.padding, "UI::Panel reserves header top_padding for title")
    pan.title = ""
    r.assert_in_delta(pan.padding, pan.top_padding, 0.01, "UI::Panel removes header top_padding when title cleared")

    dd_empty = UI::Dropdown.new([], -1)
    r.assert_equal(-1, dd_empty.selected_index, "UI::Dropdown preserves -1 selected_index")
    r.assert_equal(nil, dd_empty.selected_item, "UI::Dropdown returns nil item for -1")
    dd_stage = UI::Stage.new(width: 800, height: 600)
    dd_stage.add(dd_empty)
    dd_empty.open_popup!
    r.assert_equal(false, dd_empty.popup_open?, "UI::Dropdown does not open popup when items empty")

    dd_win = UI::Window.new("PopWin", 10, 10, width: 300, height: 200)
    dd_item = UI::Dropdown.new(["OptA", "OptB"], 0, width: 150, height: 32)
    dd_win.add(dd_item)
    dd_stage.add(dd_win)
    dd_stage.update
    dd_item.open_popup!
    r.assert(dd_stage.popup_widget.equal?(dd_item), "UI::Dropdown sets stage.popup_widget when opened")
    dd_win.visible = false
    dd_stage.update
    r.assert_equal(nil, dd_stage.popup_widget, "UI::Stage closes popup_widget when ancestor UI::Window hides")
    r.assert_equal(false, dd_item.popup_open?, "Hidden ancestor clears Dropdown popup_open? state")

    sl_step = UI::Slider.new("Vol", 50.0, 0.0, 100.0, step: 5.0)
    sl_step.value = 53.0
    r.assert_in_delta(55.0, sl_step.value, 0.01, "UI::Slider snaps value to step increment")

    th_custom = UI::Theme.new(:compact, radius: 12.0)
    r.assert_in_delta(12.0, th_custom.radius, 0.01, "UI::Theme applies keyword overrides")

    # 9. VirtualPad::Button hold across multiple frames
    hold_pad = VirtualPad.new
    hold_btn = hold_pad.add_button(:fire, x: 100.0, y: 100.0, radius: 30.0, hit_radius: 50.0)
    Input.cancel_touches
    with_stubbed_singleton_method(Window, :width, -> { 800 }) do
      with_stubbed_singleton_method(Window, :height, -> { 600 }) do
        Native::Input.push_touch(201, 0, 100.0, 100.0)
        Input.__begin_frame
        hold_pad.update
        r.assert_equal(true, hold_btn.pressed, "VirtualPad::Button pressed on frame 1")
        r.assert_equal(true, Input.action_pressed?(:fire), "VirtualPad::Button injects :fire on frame 1")
        Input.__update_step

        Native::Input.push_touch(201, 1, 105.0, 102.0)
        Input.__begin_frame
        hold_pad.update
        r.assert_equal(true, hold_btn.pressed, "VirtualPad::Button stays pressed on held frame 2")
        r.assert_equal(true, Input.action_pressed?(:fire), "VirtualPad::Button keeps :fire pressed on frame 2")
        Input.__update_step

        Native::Input.push_touch(201, 2, 105.0, 102.0)
        Input.__begin_frame
        hold_pad.update
        r.assert_equal(false, hold_btn.pressed, "VirtualPad::Button releases on touch up frame 3")
        Input.__update_step
      end
    end
    Input.cancel_touches

    # 10. UI::Widget#vanish detaches child from parent.children
    p_sp = UI::Widget.new(0, 0)
    c_sp = UI::Widget.new(10, 0, parent: p_sp)
    r.assert_equal(1, p_sp.children.length, "Parent UI::Widget holds added child")
    c_sp.vanish
    r.assert_equal(true, c_sp.vanished?, "Child UI::Widget marks vanished")
    r.assert_equal(0, p_sp.children.length, "Child UI::Widget vanish detaches from parent children")

    # 11. Collision.penetration Point vs Polygon / Ellipse / Non-uniform Rect + check_all/penetration_all/spatial
    pt_poly = Collision::Point.new(100, 100)
    tri_poly = Collision::Polygon.new([[-20, -20], [20, -20], [0, 20]], x: 100, y: 100)
    hit_pp = Collision.penetration(pt_poly, tri_poly)
    r.assert(!hit_pp.nil? && hit_pp.depth > 0.0, "Collision.penetration Point vs Polygon returns non-nil Hit")

    ellipse_sh = Collision::Circle.new(100, 100, 30, 15)
    hit_pe = Collision.penetration(Collision::Point.new(100, 108), ellipse_sh)
    r.assert(!hit_pe.nil? && hit_pe.depth > 0.0, "Collision.penetration Point vs Ellipse returns non-nil Hit")

    scaled_rect = Collision::Rect.new(90, 90, 20, 20, scale_x: 2.0, scale_y: 1.0)
    hit_psr = Collision.penetration(Collision::Point.new(112, 100), scaled_rect)
    r.assert(!hit_psr.nil? && hit_psr.depth > 0.0, "Collision.penetration Point vs scaled Rect returns non-nil Hit")

    h_sp = Sprite.new(100, 100)
    h_sp.set_collider(:circle, radius: 15)
    target_sp = Sprite.new(110, 100)
    target_sp.set_collider(:circle, radius: 15)
    r.assert_equal(1, Collision.check_all([h_sp], [target_sp]).length, "Collision.check_all detects Sprite pair")
    r.assert_equal(1, Collision.penetration_all([h_sp], [target_sp]).length, "Collision.penetration_all detects Sprite pair")
    r.assert_equal(1, Collision.check_spatial([h_sp, target_sp]).length, "Collision.check_spatial detects Sprite pair")

    # 12. Physics.constrain_distance with fixed point Array [x, y]
    pend = PhysicsSprite.new(100, 150)
    pend.mass = 1.0
    ok_fixed_dist = Physics.constrain_distance(pend, [100.0, 100.0], length: 30.0)
    r.assert_equal(true, ok_fixed_dist, "Physics.constrain_distance supports fixed [x, y] anchor without crashing")
    r.assert_in_delta(30.0, Math.hypot(pend.x - 100.0, pend.y - 100.0), 0.01, "Physics.constrain_distance pulls body to target distance from fixed [x, y]")

    # 13. Input ActionMap consume_mouse! drag-out & multi-gamepad (id=1) already-held check
    Input.define_action(:test_click_act, mouse: [:left])
    raw_mouse_down = false
    with_stubbed_singleton_method(Native::Input, :mouse_pressed?, ->(b) { b == 0 && raw_mouse_down }) do
      with_stubbed_singleton_method(Native::Input, :mouse_push?, ->(_b) { false }) do
        with_stubbed_singleton_method(Native::Input, :mouse_release?, ->(_b) { false }) do
          Input.__begin_frame
          Input.__update_step

          raw_mouse_down = true
          Input.__begin_frame
          Input.consume_mouse!
          r.assert_equal(false, Input.action_push?(:test_click_act), "Action push suppressed while mouse consumed")
          Input.__update_step

          Input.__begin_frame
          r.assert_equal(false, Input.action_push?(:test_click_act), "Dragging out after consume_mouse! does not falsely fire action_push?")
          Input.__update_step
        end
      end
    end
    Input.clear_action(:test_click_act)

    Input.define_action(:test_p2_btn, gamepad: [:a])
    p2_btn_held = true
    with_stubbed_singleton_method(Native::Input, :gamepad_button_pressed?, ->(pid, b) { pid == 1 && b == 0 && p2_btn_held }) do
      Input.__begin_frame
      Input.__update_step
      Input.__begin_frame
      r.assert_equal(false, Input.action_push?(:test_p2_btn, 1), "Pre-held gamepad id=1 button does not falsely fire action_push? on first check")
      Input.__update_step
    end
    Input.clear_action(:test_p2_btn)

    # 14. Tweenable#update_tweens safe on kill+re-register in callback & Tween#finish respects yoyo
    tw_sp = Sprite.new(0, 0)
    tw_sp.tween.to(3, x: 50.0).call do
      tw_sp.kill_tweens
      tw_sp.tween.to(60, y: 99.0)
    end
    tw_sp.update_tweens(6)
    r.assert_equal(1, tw_sp.tween_count, "Re-registered tween inside callback is not deleted by update_tweens")

    yoyo_sp = Sprite.new(10, 20)
    yt = yoyo_sp.tween.to(60, x: 100.0).yoyo
    yoyo_sp.update_tweens(30)
    yt.finish
    r.assert_in_delta(10.0, yoyo_sp.x, 0.01, "Tween#finish restores initial value for yoyo tween")

    # 15. Audio :master bus unification with Audio.master_volume & SE default max_polyphony=4 & Sound#resume
    r.assert(Sound.instance_methods(false).include?(:resume), "Sound#resume is a public method")
    old_master = Audio.master_volume
    old_se = Audio.bus_volume(:se)
    Audio.set_bus_volume(:master, 0.5)
    Audio.set_bus_volume(:se, 0.5)
    r.assert_in_delta(0.5, Audio.master_volume, 0.01, "Audio.set_bus_volume(:master) updates Audio.master_volume directly")
    r.assert_in_delta(0.5, Audio.bus_volume(:master), 0.01, "Audio.bus_volume(:master) reads Audio.master_volume")
    se_test = SoundEffect.tone(440, 0.02)
    se_test.bus = :se
    se_test.volume = 1.0
    r.assert_in_delta(0.5, se_test.instance_variable_get(:@native).volume, 0.01, "Sound volume applies :se bus without double-multiplying :master")
    r.assert_equal(4, se_test.max_polyphony, "SoundEffect (:se) defaults max_polyphony to 4")
    Audio.set_bus_volume(:master, old_master)
    Audio.set_bus_volume(:se, old_se)

    # 16. Standalone Bone negative scale_x angle, apply_to, Tween & IK consistency
    b_flip_root = Bone.new(0, 0, scale_x: -1.0)
    b_flip_child = Bone.new(10, 0, length: 20.0, parent: b_flip_root)
    b_flip_child.angle = 30.0
    r.assert_in_delta(-30.0, b_flip_child.world_angle, 0.001, "Mirrored parent Bone flips child world_angle direction")
    b_flip_child.world_angle = 45.0
    r.assert_in_delta(45.0, b_flip_child.world_angle, 0.001, "Bone#world_angle= compensates mirrored parent scale_x")
    synced_sp = Sprite.new(0, 0)
    b_flip_child.apply_to(synced_sp)
    r.assert_in_delta(b_flip_child.world_x, synced_sp.x, 0.001, "Bone#apply_to syncs world_x to Sprite#x")
    r.assert_in_delta(b_flip_child.world_angle, synced_sp.angle, 0.001, "Bone#apply_to syncs world_angle to Sprite#angle")
    r.assert_in_delta(b_flip_child.world_scale_x, synced_sp.scale_x, 0.001, "Bone#apply_to syncs world_scale_x to Sprite#scale_x")
    b_flip_root.tween.to(10, angle: 90.0)
    10.times { b_flip_root.update }
    r.assert_in_delta(90.0, b_flip_root.angle, 0.01, "Bone#tween animates angle via Bone#update")

    b_up = Bone.new(0, 0, length: 30.0, scale_x: -1.0)
    b_lo = Bone.new(30, 0, length: 30.0, parent: b_up)
    Bone.solve_two_bone(b_up, b_lo, 20.0, 20.0)
    tip_x, tip_y = b_lo.tip_world_pos
    r.assert_in_delta(20.0, tip_x, 0.5, "Bone.solve_two_bone reaches target X under negative scale_x")
    r.assert_in_delta(20.0, tip_y, 0.5, "Bone.solve_two_bone reaches target Y under negative scale_x")

    # 17. Sprite Animator offset_x/offset_y applies visually without shifting collider
    anim_sp = Sprite.new(100, 100)
    anim_sp.width = 20
    anim_sp.height = 20
    anim_sp.set_collider(:circle, radius: 5)
    anim_sp.add_animation(:walk, [nil, nil], wait: 1, offset_x: [10.0, 25.0], offset_y: [5.0, -5.0])
    anim_sp.play_animation(:walk)
    r.assert_in_delta(100.0, anim_sp.collider.center_x, 0.001, "Animator offset_x does not shift collider center_x on play")
    r.assert_in_delta(100.0, anim_sp.collider.center_y, 0.001, "Animator offset_y does not shift collider center_y on play")
    anim_sp.update_animation
    r.assert_in_delta(100.0, anim_sp.collider.center_x, 0.001, "Animator offset_x does not shift collider center_x on frame advance")
    anim_sp.stop_animation
    r.assert_in_delta(100.0, anim_sp.collider.center_x, 0.001, "Animator stop_animation keeps collider center_x")

    # 18. Physics torque arm uses collider COM (non-center anchor) & capsule skips 90-deg snap
    floor_rect = Collision::Rect.new(-90, 190, 400, 20)
    tl_box = PhysicsSprite.new(100, 175, nil, width: 20, height: 20, anchor: :top_left)
    tl_box.set_collider(:rect, width: 20, height: 20)
    tl_box.vy = 2.0
    hit_tl = Collision.penetration(tl_box.collider, floor_rect)
    res_tl = Physics.resolve_static(hit_tl, tl_box, floor_rect)
    r.assert_in_delta(0.0, res_tl.omega, 0.001, "Physics.resolve_static uses collider center_x/y as torque origin for :top_left anchor")

    capsule = PhysicsSprite.new(110, 178)
    capsule.set_collider(:rect, width: 20, height: 30, radius: 10)
    capsule.angle = 8.0
    capsule.vy = 0.2
    hit_cap = Collision.penetration(capsule.collider, floor_rect)
    res_cap = Physics.resolve_static(hit_cap, capsule, floor_rect)
    r.assert_in_delta(0.0, res_cap.d_angle, 0.0001, "Physics.resolve_static does not snap rounded Rect (capsule) to 90 degrees")

    # 19. UI::Theme.apply_overrides & UI.theme without public_send
    prev_theme = UI.theme
    custom_theme = UI::Theme.new(:compact, radius: 10.0)
    r.assert_in_delta(10.0, custom_theme.radius, 0.001, "UI::Theme applies overrides without public_send")
    UI.theme(custom_theme, padding: 14.0)
    r.assert_in_delta(14.0, UI.theme.padding, 0.001, "UI.theme updates Theme overrides cleanly")
    UI.theme = prev_theme

    # 20. PhysicsSprite#update integrates velocity/omega for dynamic bodies, skips static, and updates tweens
    dyn_ps = PhysicsSprite.new(10.0, 20.0, nil, vx: 3.0, vy: -2.0, omega: 5.0, mass: 1.0)
    dyn_ps.set_collider(:circle, radius: 10)
    dyn_ps.tween.to(60, alpha: 100)
    dyn_ps.update
    r.assert_in_delta(13.0, dyn_ps.x, 0.001, "PhysicsSprite#update integrates vx into x")
    r.assert_in_delta(18.0, dyn_ps.y, 0.001, "PhysicsSprite#update integrates vy into y")
    r.assert_in_delta(5.0, dyn_ps.angle, 0.001, "PhysicsSprite#update integrates omega into angle")
    r.assert_in_delta(13.0, dyn_ps.collider.center_x, 0.001, "PhysicsSprite#update syncs collider position")
    r.assert(dyn_ps.alpha < 255, "PhysicsSprite#update calls super to advance sprite tweens")

    static_ps = PhysicsSprite.new(50.0, 60.0, nil, vx: 5.0, vy: 5.0, omega: 10.0, mass: 0.0)
    static_ps.update
    r.assert_in_delta(50.0, static_ps.x, 0.001, "PhysicsSprite#update does not move static body (mass=0)")
    r.assert_in_delta(0.0, static_ps.angle, 0.001, "PhysicsSprite#update does not rotate static body (mass=0)")

    # 21. Frame-based Camera#shake/update, Scene#frames/fade & removed elapsed, Input.vibrate
    cam_f = Camera.new(x: 0.0, y: 0.0)
    cam_f.shake(10.0, 4)
    cam_f.update
    r.assert(cam_f.shake_intensity > 0.0, "Camera#shake stays active after 1 of 4 frames")
    3.times { cam_f.update }
    r.assert_in_delta(0.0, cam_f.shake_intensity, 0.001, "Camera#shake ends after exact 4 frames")

    r.assert(!Scene.respond_to?(:elapsed) && !Scene.instance_methods.include?(:elapsed), "Scene#elapsed removed in favor of Scene#frames")
    s_a = Scene.new
    s_b = Scene.new
    Scene.clear
    Scene.change(s_a)
    Scene.call
    r.assert_equal(1, Scene.frames, "Scene.frames increments by 1 on first call")
    Scene.change(s_b, fade: 4)
    Scene.call # starts fade out (half=2f)
    r.assert(Scene.transitioning?, "Scene.change(fade: 4) enters transitioning state")
    2.times { Scene.call } # 2 frames fade out -> switches to s_b, starts fade in
    r.assert_equal(s_b, Scene.current, "Scene fade-out finishes after 2 frames (half of fade: 4)")
    2.times { Scene.call } # 2 frames fade in
    r.assert_equal(false, Scene.transitioning?, "Scene fade-in finishes after 2 more frames")
    Scene.clear

    # Input.vibrate / vibrate_gamepad accept frames and convert to seconds for Native
    Input.vibrate(12)
    Input.vibrate_gamepad(0.5, 0.5, 12, 0)
    r.assert(true, "Input.vibrate and vibrate_gamepad accept frame durations cleanly")

    # 22. Sprite#anchor=(nil) falls back to :center
    sp_anc = Sprite.new(0, 0, nil, width: 20, height: 20)
    sp_anc.anchor = :top_left
    sp_anc.anchor = nil
    r.assert_equal(:center, sp_anc.anchor, "Sprite#anchor=(nil) falls back to :center symbol")
    r.assert_in_delta(0.5, sp_anc.anchor_x, 0.001, "Sprite#anchor=(nil) falls back to anchor_x=0.5")
    r.assert_in_delta(0.5, sp_anc.anchor_y, 0.001, "Sprite#anchor=(nil) falls back to anchor_y=0.5")

    # 23. Unknown symbol validation raises ArgumentError across core converters
    assert_arg_err = lambda do |label, &blk|
      raised = false
      begin
        blk.call
      rescue ArgumentError
        raised = true
      end
      r.assert(raised, label)
    end
    assert_arg_err.call("Backend.normalize_color(:orange) raises ArgumentError") { Backend.normalize_color(:orange) }
    assert_arg_err.call("Backend.normalize_blend_mode(:invalid_blend) raises ArgumentError") { Backend.normalize_blend_mode(:invalid_blend) }
    assert_arg_err.call("Tween unknown property raises ArgumentError") { Tween.new(Sprite.new).to(10, unknown_prop: 1.0).update }
    assert_arg_err.call("Easing.calc(:unknown_ease, 0.5) raises ArgumentError") { Easing.calc(:unknown_ease, 0.5) }
    prev_cursor = Window.cursor
    assert_arg_err.call("Window.cursor = :invalid_cursor raises ArgumentError") { Window.cursor = :invalid_cursor }
    r.assert_equal(prev_cursor, Window.cursor, "Window.cursor stays unchanged after invalid assignment")
    assert_arg_err.call("Window.scale_mode = :invalid_scale_mode raises ArgumentError") { Window.scale_mode = :invalid_scale_mode }

    # 24. VirtualPad default z-order is Float::INFINITY
    vp_def = VirtualPad.new
    r.assert_equal(Float::INFINITY, vp_def.z, "VirtualPad default z-order is Float::INFINITY")

    # 25. Color & alpha 0..255 + pure preset & RGB/RGBA unification
    r.assert_equal([255, 0, 0, 255], Color::RED.to_a, "Color::RED is pure red [255,0,0,255]")
    r.assert_equal([0, 255, 0, 255], Color::GREEN.to_a, "Color::GREEN is pure green [0,255,0,255]")
    r.assert_equal([0, 0, 255, 255], Color::BLUE.to_a, "Color::BLUE is pure blue [0,0,255,255]")
    r.assert_equal(Color::RED.to_f4, Backend.normalize_color(:red), ":red symbol matches Color::RED")
    r.assert_equal(Color::YELLOW.to_f4, Backend.normalize_color(:yellow), ":yellow symbol matches Color::YELLOW")

    prev_bg = Window.bg_color
    r.assert(prev_bg.is_a?(Color), "Window.bg_color returns a Color instance")
    Window.bg_color = [10, 20, 30]
    r.assert_equal(Color.new(10, 20, 30, 255), Window.bg_color, "Window.bg_color= stores normalized Color")
    Window.bg_color = prev_bg

    r.assert_equal(255, Canvas.new.global_alpha, "Canvas#global_alpha defaults to 255")

    m_v = Mesh.from_vertices([
      0.0, 0.0, 0.0, 0.0, 255, 128, 64, 200,
      10.0, 0.0, 1.0, 0.0, 255, 128, 64, 200,
      0.0, 10.0, 0.0, 1.0, 255, 128, 64, 200
    ])
    v0 = m_v.get_vertex(0)
    r.assert_in_delta(255.0, v0[4], 1.0, "Mesh.from_vertices R uses 0..255 scale")
    r.assert_in_delta(128.0, v0[5], 1.0, "Mesh.from_vertices G uses 0..255 scale")
    r.assert_in_delta(64.0, v0[6], 1.0, "Mesh.from_vertices B uses 0..255 scale")
    r.assert_in_delta(200.0, v0[7], 1.0, "Mesh.from_vertices A uses 0..255 scale")

    em_col = ParticleEmitter.new
    r.assert_in_delta(12.0, em_col.color_var, 0.01, "ParticleEmitter#color_var defaults to 12.0 (0..255 scale)")
    r.assert_in_delta(12.0, em_col.to_h[:color_var], 0.01, "ParticleEmitter#to_h exports 0..255 color_var")

    # 26. Optional extension modules are isolated from core require "zenoo"
    r.assert_equal(%i[VertexBuffer Ribbon Canvas SoundEffect Easing Tween Tweenable Tilemap UI Bone SkinnedMesh ParticleEmitter ParticleSystem VirtualPad Scene GameScene Profiler Physics PhysicsSprite],
                   CORE_EXT_ISOLATION[:ext_hidden],
                   "Extension and internal constants are undefined on core require 'zenoo'")
    r.assert_equal(%i[Window Sprite Collision Mesh],
                   CORE_EXT_ISOLATION[:core_present],
                   "Core constants remain loaded in core")
    r.assert(CORE_EXT_ISOLATION[:core_slimmed],
             "Extracted Mesh shapes/ribbon and Collision penetration/spatial methods are absent from core before requiring ext")

    # 27. Window.camera block-only temporary switch & without_camera nested override
    cam_inner = Camera.new(x: 123.0, y: 456.0)
    assert_arg_err.call("Window.camera(cam) without block raises ArgumentError") { Window.camera(cam_inner) }
    inner_active = nil
    Window.without_camera do
      Window.camera(cam_inner) do
        inner_active = Window.active_camera
      end
      r.assert_equal(nil, Window.active_camera, "Window.without_camera restores nil active_camera after nested Window.camera block")
    end
    r.assert(inner_active.equal?(cam_inner), "Window.camera(cam) { ... } works even inside Window.without_camera")

    # 28. Window.clear does not permanently overwrite Window.bg_color
    prev_bg2 = Window.bg_color
    Window.bg_color = :blue
    Window.clear(:red)
    r.assert_equal(Color::BLUE, Window.bg_color, "Window.clear(:red) preserves Window.bg_color")
    Window.bg_color = prev_bg2

    # 29. Camera.new defaults center to (Window.width * 0.5, Window.height * 0.5)
    with_stubbed_singleton_method(Window, :width, -> { 800 }) do
      with_stubbed_singleton_method(Window, :height, -> { 600 }) do
        cam_def = Camera.new
        r.assert_in_delta(400.0, cam_def.x, 0.01, "Camera.new defaults x to Window.width * 0.5")
        r.assert_in_delta(300.0, cam_def.y, 0.01, "Camera.new defaults y to Window.height * 0.5")
      end
    end

    # 30. VirtualPad Stick & GestureZone consume captured touches and prevent mouse emulation leak
    pad_c = VirtualPad.new
    stick_c = pad_c.add_stick(zone: :left_half, fixed_x: 120.0, fixed_y: 450.0)
    gest_c = pad_c.add_gesture(zone: :right_half, tap_action: :tap_test)
    Input.cancel_touches
    with_stubbed_singleton_method(Window, :width, -> { 800 }) do
      with_stubbed_singleton_method(Window, :height, -> { 600 }) do
        Native::Input.push_touch(301, 0, 120.0, 450.0)
        Input.__begin_frame
        pad_c.update
        r.assert(stick_c.touch && stick_c.touch.consumed?, "VirtualPad::Stick consumes captured touch")
        r.assert_equal(false, Input.mouse_pressed?(:left), "Stick touch does not leak into Input.mouse_pressed?(:left) on frame 1")
        Input.__update_step

        Native::Input.push_touch(301, 1, 160.0, 450.0)
        Input.__begin_frame
        pad_c.update
        r.assert(stick_c.moving?, "VirtualPad::Stick stays active across frames despite self-consume")
        r.assert_equal(false, Input.mouse_pressed?(:left), "Stick touch does not leak into Input.mouse_pressed?(:left) on frame 2")
        Input.__update_step

        Native::Input.push_touch(301, 2, 160.0, 450.0)
        Input.__begin_frame
        pad_c.update
        Input.__update_step

        # Dedicated GestureZone tap also blocks mouse leak and still fires on release
        Native::Input.push_touch(302, 0, 600.0, 300.0)
        Input.__begin_frame
        pad_c.update
        r.assert_equal(false, Input.mouse_pressed?(:left), "GestureZone active touch does not leak into Input.mouse_pressed?(:left)")
        Input.__update_step

        Native::Input.push_touch(302, 2, 600.0, 300.0)
        Input.__begin_frame
        pad_c.update
        r.assert_equal(true, Input.action_pressed?(:tap_test), "GestureZone fires tap_action on release after active consume")
        r.assert_equal(false, Input.mouse_release?(:left), "GestureZone release does not leak into Input.mouse_release?(:left)")
        Input.__update_step
      end
    end
    Input.cancel_touches

    # 31. Physics.resolve accepts plain static Sprite alongside PhysicsSprite
    dyn_ball = PhysicsSprite.new(100, 100)
    dyn_ball.set_collider(:circle, radius: 15)
    dyn_ball.vx = 5.0
    dyn_ball.vy = 0.0
    dyn_ball.restitution = 0.8
    wall_sp = Sprite.new(125, 100)
    wall_sp.set_collider(:circle, radius: 15)
    wall_hit = Collision.penetration(dyn_ball, wall_sp)
    r.assert(!wall_hit.nil?, "Collision.penetration hits plain static Sprite")
    pair_res = Physics.resolve(wall_hit, dyn_ball, wall_sp)
    r.assert(!pair_res.nil?, "Physics.resolve returns PairResponse against plain Sprite")
    pair_res.apply_to(dyn_ball, wall_sp)
    r.assert(dyn_ball.vx < 0.0 && dyn_ball.x < 100.0, "Physics.resolve bounces dynamic PhysicsSprite off plain Sprite")
    r.assert_in_delta(125.0, wall_sp.x, 0.001, "Physics.resolve leaves plain static Sprite unmoved")

    # 32. ParticleSystem#remove_emitter allows removing down to 0 emitters
    ps_rem = ParticleSystem.new(0, 0)
    ps_rem.add_emitter
    r.assert_equal(1, ps_rem.emitters.length, "ParticleSystem holds 1 added emitter")
    ps_rem.remove_emitter(0)
    r.assert_equal(0, ps_rem.emitters.length, "ParticleSystem#remove_emitter allows 0 emitters")

    # 33. Input.clear_action restores built-in defaults & mouse_dx/dy/mouse_world_x/y
    Input.define_action(:custom_tmp, keys: [:k])
    Input.clear_action
    r.assert_equal(nil, Input.actions[:custom_tmp], "Input.clear_action removes custom action")
    r.assert(!Input.actions[:left].nil? && !Input.actions[:ui_accept].nil?, "Input.clear_action preserves built-in actions")

    cur_raw_x = 100.0
    cur_raw_y = 200.0
    Input.cancel_touches
    Input.instance_variable_set(:@using_touch, false)
    Input.instance_variable_set(:@touch_guard_frames, 0)
    with_stubbed_singleton_method(Native::Input, :mouse_x, -> { cur_raw_x }) do
      with_stubbed_singleton_method(Native::Input, :mouse_y, -> { cur_raw_y }) do
        Input.__begin_frame
        Input.__update_step
        cur_raw_x = 115.0
        cur_raw_y = 190.0
        Input.__begin_frame
        r.assert_in_delta(15.0, Input.mouse_dx, 0.01, "Input.mouse_dx computes frame delta X")
        r.assert_in_delta(-10.0, Input.mouse_dy, 0.01, "Input.mouse_dy computes frame delta Y")
        cam_mw = Camera.new(x: 500.0, y: 400.0, offset_x: 0.0, offset_y: 0.0)
        Window.camera(cam_mw) do
          r.assert_in_delta(615.0, Input.mouse_world_x, 0.01, "Input.mouse_world_x applies active camera")
          r.assert_in_delta(590.0, Input.mouse_world_y, 0.01, "Input.mouse_world_y applies active camera")
        end
        Input.__update_step
      end
    end

    # 34. Animator#offset_x/y does not shift collider & UI::Widget#update safe when child vanishes
    anim_sp2 = Sprite.new(50, 60, nil, width: 20, height: 20)
    anim_sp2.set_collider(:circle, radius: 10)
    anim_sp2.add_animation(:move, [Object.new], wait: 1, offset_x: 25.0, offset_y: -15.0)
    anim_sp2.play_animation(:move)
    r.assert_in_delta(50.0, anim_sp2.collider.center_x, 0.01, "Animator offset_x does not move collider center_x")
    r.assert_in_delta(60.0, anim_sp2.collider.center_y, 0.01, "Animator offset_y does not move collider center_y")

    par_v = UI::Widget.new(0, 0)
    second_updated = false
    ch_v1 = UI::Widget.new(0, 0, parent: par_v)
    ch_v1.define_singleton_method(:update) { vanish }
    ch_v2 = UI::Widget.new(0, 0, parent: par_v)
    ch_v2.define_singleton_method(:update) { second_updated = true }
    par_v.update
    r.assert_equal(true, ch_v1.vanished?, "First child vanished during UI::Widget#update")
    r.assert_equal(true, second_updated, "Second child still updates when first child vanishes during UI::Widget#update")

    # 35. Sound polyphony voice cloning (no disk reload), per-voice oneshot volume, and LRU cache limit
    Audio.clear_cache
    wav_path = File.expand_path("../assets/sounds/sample.wav", __dir__)
    snd_poly = Sound.load(wav_path, max_polyphony: 3, min_interval: 0.0, dedup_frame: false)
    cloned_native = snd_poly.instance_variable_get(:@native).clone_voice
    r.assert(cloned_native.is_a?(Native::Sound), "Native::Sound#clone_voice returns a Native::Sound instance")

    disk_reloads = 0
    with_stubbed_singleton_method(Native::Sound, :load, ->(*_) { disk_reloads += 1; nil }) do
      snd_poly.play
      snd_poly.play
    end
    r.assert_equal(0, disk_reloads, "Sound multi-polyphony clones voice without calling Native::Sound.load")
    snd_poly.stop

    old_se_bus = Audio.bus_volume(:se)
    Audio.set_bus_volume(:se, 1.0)
    oneshot_snd = Sound.play(wav_path, volume: 1.0, max_polyphony: 3, min_interval: 0.0, dedup_frame: false)
    Sound.play(wav_path, volume: 0.2, max_polyphony: 3, min_interval: 0.0, dedup_frame: false)
    voices = oneshot_snd.instance_variable_get(:@voices)
    r.assert(voices.length >= 2, "Sound.play allocates multiple voices when overlapping")
    r.assert_in_delta(1.0, voices[0].volume, 0.02, "Second Sound.play(volume: 0.2) does not clobber earlier voice volume")
    r.assert_in_delta(0.2, voices[1].volume, 0.02, "Second Sound.play(volume: 0.2) applies requested volume to its own voice")
    oneshot_snd.stop
    Audio.set_bus_volume(:se, old_se_bus)

    Audio.clear_cache
    with_stubbed_singleton_method(Sound, :load, ->(*_) { Sound.from_pcm([0.0] * 128) }) do
      (Audio::ONESHOT_CACHE_LIMIT + 5).times do |idx|
        Audio.__cached_oneshot("fake_sfx_#{idx}.wav", :se, false, 3, 0.0, false, :stop_oldest)
      end
    end
    cache_hash = Audio.instance_variable_get(:@oneshot_cache)
    r.assert_equal(Audio::ONESHOT_CACHE_LIMIT, cache_hash.size, "Audio oneshot cache evicts idle entries at ONESHOT_CACHE_LIMIT")
    Audio.clear_cache
    r.assert_equal(0, cache_hash.size, "Audio.clear_cache empties @oneshot_cache")

    # 36. Hierarchical UI::Widget property helpers (world_z, world_alpha, world_visible?, blend inheritance)
    h_root = UI::Widget.new(0, 0, z: 100.0, blend: nil)
    h_root.alpha = 128
    h_child = UI::Widget.new(0, 0, parent: h_root, z: 2.0)
    h_child.alpha = 128
    h_grand = UI::Widget.new(0, 0, parent: h_child, z: -1.0, blend: :add)
    r.assert_in_delta(102.0, h_child.world_z, 0.001, "Child UI::Widget world_z adds parent z")
    r.assert_in_delta(101.0, h_grand.world_z, 0.001, "Grandchild UI::Widget world_z accumulates ancestor z")
    expected_child_alpha = (128.0 / 255.0) * (128.0 / 255.0) * 255.0
    r.assert_in_delta(expected_child_alpha, h_child.world_alpha, 0.1, "Child UI::Widget world_alpha multiplies parent alpha")
    r.assert_equal(true, h_grand.world_visible?, "Grandchild UI::Widget world_visible? is true when all ancestors visible")
    h_root.visible = false
    r.assert_equal(false, h_child.world_visible?, "Child UI::Widget world_visible? is false when root visible=false")
    r.assert_equal(false, h_grand.world_visible?, "Grandchild UI::Widget world_visible? is false when root visible=false")
    h_root.visible = true
    h_child.vanish
    r.assert_equal(false, h_grand.world_visible?, "Grandchild UI::Widget world_visible? becomes false after parent vanish")
    r.assert_equal(nil, h_root.blend, "UI::Widget#blend defaults to nil (inherit / root :alpha)")
    r.assert_equal(:add, h_grand.blend, "Explicit child UI::Widget blend overrides default")
    h_grand.blend = nil
    r.assert_equal(nil, h_grand.blend, "UI::Widget#blend = nil reverts to inherit")

    # 37. Root UI::Widget#world_x/y matches transformed anchor & Physics.constrain_* uses offset:/point:
    ap_root = UI::Widget.new(200, 200, width: 100, height: 100, anchor: :top_left, pivot: :center)
    ap_child = UI::Widget.new(0, 0, parent: ap_root)
    r.assert_in_delta(200.0, ap_root.world_x, 0.001, "Untransformed root UI::Widget world_x equals x")
    r.assert_in_delta(200.0, ap_root.world_y, 0.001, "Untransformed root UI::Widget world_y equals y")
    r.assert_in_delta(ap_root.world_x, ap_child.world_x, 0.001, "Child (0,0) matches untransformed root world_x")
    r.assert_in_delta(ap_root.world_y, ap_child.world_y, 0.001, "Child (0,0) matches untransformed root world_y")

    ap_root.scale = 2.0
    r.assert_in_delta(150.0, ap_root.world_x, 0.001, "Scaled root UI::Widget world_x reflects pivot-centered scale")
    r.assert_in_delta(150.0, ap_root.world_y, 0.001, "Scaled root UI::Widget world_y reflects pivot-centered scale")
    r.assert_in_delta(ap_root.world_x, ap_child.world_x, 0.001, "Child (0,0) matches scaled root world_x")
    r.assert_in_delta(ap_root.world_y, ap_child.world_y, 0.001, "Child (0,0) matches scaled root world_y")

    ap_root.scale = 1.0
    ap_root.angle = 90.0
    r.assert_in_delta(300.0, ap_root.world_x, 0.001, "Rotated root UI::Widget world_x reflects pivot-centered rotation")
    r.assert_in_delta(200.0, ap_root.world_y, 0.001, "Rotated root UI::Widget world_y reflects pivot-centered rotation")
    r.assert_in_delta(ap_root.world_x, ap_child.world_x, 0.001, "Child (0,0) matches rotated root world_x")
    r.assert_in_delta(ap_root.world_y, ap_child.world_y, 0.001, "Child (0,0) matches rotated root world_y")

    cp_body = PhysicsSprite.new(0, 0)
    r.assert_equal(true, Physics.constrain_point(cp_body, 50, 20, offset: [10, 0]), "Physics.constrain_point accepts offset:")
    r.assert_equal(true, Physics.constrain_pin(cp_body, nil, point: [100, 100], offset_a: [10, 0]), "Physics.constrain_pin accepts point: and offset_a:")
    r.assert_equal(true, Physics.constrain_distance(cp_body, [100, 100], length: 30, offset_a: [10, 0]), "Physics.constrain_distance accepts offset_a:")

    old_kw_errors = 0
    begin
      Physics.constrain_point(cp_body, 50, 20, anchor: [10, 0])
    rescue ArgumentError
      old_kw_errors += 1
    end
    begin
      Physics.constrain_pin(cp_body, nil, pivot: [100, 100])
    rescue ArgumentError
      old_kw_errors += 1
    end
    begin
      Physics.constrain_distance(cp_body, [100, 100], length: 30, anchor_a: [10, 0])
    rescue ArgumentError
      old_kw_errors += 1
    end
    r.assert_equal(3, old_kw_errors, "Physics.constrain_* rejects removed anchor/pivot/anchor_a keywords with ArgumentError")

    # 38. UI input consumption (keyboard/wheel/right-click/zero-delay capture), keyboard navigation, and widget fixes
    Input.__begin_frame
    pressed_codes = {}
    pushed_codes  = {}
    rep_codes     = {}
    rel_codes     = {}
    chars_buf     = []
    wheel_y_val   = 0.0
    mouse_btns    = { 0 => [false, false, false], 1 => [false, false, false], 2 => [false, false, false] }
    cur_mx = 0.0
    cur_my = 0.0

    with_stubbed_singleton_method(Native::Input, :key_pressed?, ->(c) { !!pressed_codes[c] }) do
      with_stubbed_singleton_method(Native::Input, :key_push?, ->(c) { !!pushed_codes[c] }) do
        with_stubbed_singleton_method(Native::Input, :key_repeat?, ->(c) { !!rep_codes[c] }) do
          with_stubbed_singleton_method(Native::Input, :key_release?, ->(c) { !!rel_codes[c] }) do
            with_stubbed_singleton_method(Native::Input, :input_chars, -> { chars_buf.dup }) do
              with_stubbed_singleton_method(Native::Input, :mouse_wheel_y, -> { wheel_y_val }) do
                with_stubbed_singleton_method(Native::Input, :mouse_wheel, -> { wheel_y_val }) do
                  with_stubbed_singleton_method(Native::Input, :mouse_wheel_x, -> { 0.0 }) do
                    with_stubbed_singleton_method(Native::Input, :mouse_x, -> { cur_mx }) do
                      with_stubbed_singleton_method(Native::Input, :mouse_y, -> { cur_my }) do
                        with_stubbed_singleton_method(Native::Input, :mouse_pressed?, ->(b) { (mouse_btns[b] || [false, false, false])[0] }) do
                          with_stubbed_singleton_method(Native::Input, :mouse_push?, ->(b) { (mouse_btns[b] || [false, false, false])[1] }) do
                            with_stubbed_singleton_method(Native::Input, :mouse_release?, ->(b) { (mouse_btns[b] || [false, false, false])[2] }) do
                              w_code = Input.resolve_key(:w)
                              Input.__begin_frame
                              pressed_codes[w_code] = true
                              pushed_codes[w_code]  = true
                              rep_codes[w_code]     = true
                              rel_codes[w_code]     = true
                              chars_buf << "w"
                              wheel_y_val = 2.0

                              r.assert_equal(true, Input.key_push?(:w), "Before consume_keyboard!, key_push?(:w) is true")
                              r.assert_equal(true, Input.action_push?(:up), "Before consume_keyboard!, action_push?(:up) is true")
                              Input.consume_keyboard!
                              r.assert_equal(true, Input.keyboard_consumed?, "keyboard_consumed? is true after consume_keyboard!")
                              r.assert_equal(false, Input.key_pressed?(:w), "consume_keyboard! suppresses key_pressed?")
                              r.assert_equal(false, Input.key_push?(:w), "consume_keyboard! suppresses key_push?")
                              r.assert_equal(false, Input.key_repeat?(:w), "consume_keyboard! suppresses key_repeat?")
                              r.assert_equal(false, Input.key_release?(:w), "consume_keyboard! suppresses key_release?")
                              r.assert_equal([], Input.input_chars, "consume_keyboard! suppresses input_chars")
                              r.assert_equal(false, Input.action_pressed?(:up), "consume_keyboard! suppresses keyboard action_pressed?")
                              r.assert_in_delta(0.0, Input.action_strength(:up), 0.001, "consume_keyboard! suppresses keyboard action_strength")
                              Input.__update_step

                              # Next frame resets and does NOT spuriously re-trigger action_push? while :w remains held
                              pushed_codes.clear
                              rep_codes.clear
                              rel_codes.clear
                              chars_buf.clear
                              Input.__begin_frame
                              r.assert_equal(false, Input.keyboard_consumed?, "Next frame resets keyboard_consumed?")
                              r.assert_equal(true, Input.key_pressed?(:w), "Next frame restores key_pressed?(:w)")
                              r.assert_equal(false, Input.action_push?(:up), "Held :w does not falsely trigger action_push? after consume_keyboard!")
                              Input.consume_mouse_wheel!
                              r.assert_equal(true, Input.mouse_wheel_consumed?, "mouse_wheel_consumed? is true after consume_mouse_wheel!")
                              r.assert_in_delta(0.0, Input.mouse_wheel_y, 0.001, "consume_mouse_wheel! suppresses mouse_wheel_y")
                              r.assert_in_delta(0.0, Input.mouse_wheel, 0.001, "consume_mouse_wheel! suppresses mouse_wheel")
                              Input.__update_step

                              # Clear held keys and exercise UI Stage: zero-delay mouse_captured?, right-click/wheel/keyboard isolation, widgets
                              pressed_codes.clear
                              wheel_y_val = 0.0
                              Input.cancel_touches

                              st = UI::Stage.new(width: 800, height: 600, keyboard_navigation: true)
                              cancel_hits = 0
                              st.on_cancel { cancel_hits += 1 }
                              pnl = UI::Panel.new(10, 10, width: 320, height: 400, padding: 8, gap: 6)
                              tb1 = UI::TextBox.new("AB", max_length: 4, password: true, height: 26)
                              tb2 = UI::TextBox.new("", max_length: 5, height: 26)
                              lbl_dyn = UI::Label.new("A")
                              row_a = UI::HBox.new(height: 26, padding: 0, gap: 6)
                              row_b = UI::HBox.new(height: 26, padding: 0, gap: 6)
                              rb1 = UI::RadioButton.new("R1", true, group: :grp)
                              rb2 = UI::RadioButton.new("R2", false, group: :grp)
                              row_a.add(lbl_dyn)
                              row_a.add(rb1)
                              row_b.add(rb2)
                              sl_val_hits = 0
                              sl_u = UI::Slider.new("Vol", 50.0, 0.0, 100.0, step: 10.0) { sl_val_hits += 1 }
                              sp_val_hits = 0
                              sp_u = UI::Spinner.new("Cnt", 2, min: 0, max: 10, step: 1) { sp_val_hits += 1 }
                              dd_u = UI::Dropdown.new(["X", "Y", "Z"], 0)
                              tabs_u = UI::Tabs.new(["T0", "T1"], 0)
                              btn_clicks = 0
                              btn_u = UI::Button.new("Go") { btn_clicks += 1 }
                              [tb1, tb2, row_a, row_b, sl_u, sp_u, dd_u, tabs_u, btn_u].each { |c| pnl.add(c) }
                              st.add(pnl)

                              # Programmatic value= must NOT fire on_change; Label#text= dirties parent layout
                              sl_u.value = 80.0
                              sp_u.value = 5
                              r.assert_equal(0, sl_val_hits, "Slider#value= does not fire on_change")
                              r.assert_equal(0, sp_val_hits, "Spinner#value= does not fire on_change")
                              st.update
                              old_lbl_w = lbl_dyn.width
                              lbl_dyn.text = "MuchLongerLabel"
                              r.assert(row_a.instance_variable_get(:@layout_dirty), "Label#text= marks parent container layout dirty")
                              st.update
                              r.assert(lbl_dyn.width > old_lbl_w, "Label#text= updates auto width after layout")

                              # Hover on panel -> zero-delay mouse_captured? becomes false immediately upon leaving!
                              step_ui = lambda do |mx, my, lp: false, ld: false, lr: false, rp: false, wy: 0.0, keys: [], chars: []|
                                cur_mx = mx
                                cur_my = my
                                wheel_y_val = wy
                                mouse_btns[0] = [ld || lp, lp, lr]
                                mouse_btns[2] = [rp, rp, false]
                                pressed_codes.clear
                                pushed_codes.clear
                                rep_codes.clear
                                chars_buf.clear
                                keys.each do |k|
                                  kc = Input.resolve_key(k)
                                  pressed_codes[kc] = true
                                  pushed_codes[kc]  = true
                                  rep_codes[kc]     = true
                                end
                                chars.each { |ch| chars_buf << ch }
                                Input.__begin_frame
                                UI.begin_frame
                                st.update
                              end

                              step_ui.call(30.0, 30.0)
                              r.assert_equal(true, UI.mouse_captured?, "UI.mouse_captured? is true while hovering UI")
                              step_ui.call(750.0, 550.0)
                              r.assert_equal(false, UI.mouse_captured?, "UI.mouse_captured? becomes false immediately on frame cursor leaves UI (no 1-frame lag)")
                              UI.end_frame
                              Input.__update_step

                              # Right click & wheel over panel consume both for game code
                              step_ui.call(30.0, 30.0, rp: true, wy: 1.5)
                              r.assert_equal(false, Input.mouse_push?(:right), "Right click on UI consumes mouse for game")
                              r.assert_in_delta(0.0, Input.mouse_wheel_y, 0.001, "Wheel over UI consumes wheel for game")
                              UI.end_frame
                              Input.__update_step

                              # TextBox focus: max_length clamp, password copy guard, non-bleed of WASD, Tab navigation
                              tb1.focus!
                              step_ui.call(700.0, 500.0, keys: [:w], chars: ["1", "2", "3", "4"])
                              r.assert_equal("AB12", tb1.text, "TextBox respects max_length: 4 clamp (got=#{tb1.text.inspect})")
                              r.assert_equal(false, Input.key_pressed?(:w), "TextBox typing suppresses :w from leaking to game")
                              UI.end_frame
                              Input.__update_step

                              orig_clip = "SAFE_CLIP"
                              with_stubbed_singleton_method(Input, :clipboard, -> { orig_clip }) do
                                with_stubbed_singleton_method(Input, :clipboard=, ->(val) { orig_clip = val }) do
                                  step_ui.call(700.0, 500.0, keys: [:left_control, :c])
                                  r.assert_equal("SAFE_CLIP", orig_clip, "Password TextBox blocks Ctrl+C copy to clipboard")
                                  UI.end_frame
                                  Input.__update_step
                                end
                              end

                              # Tab advances focus from tb1 to tb2 even while TextBox focused
                              step_ui.call(700.0, 500.0, keys: [:tab])
                              r.assert(st.focused_widget.equal?(tb2), "Tab moves focus from tb1 to tb2")
                              UI.end_frame
                              Input.__update_step

                              # Focus Slider -> Right steps value & fires on_change; Button -> Enter triggers click
                              sl_u.focus!
                              step_ui.call(700.0, 500.0, keys: [:right])
                              r.assert_in_delta(90.0, sl_u.value, 0.01, "Keyboard :right increments Slider value")
                              r.assert_equal(1, sl_val_hits, "Slider keyboard step fires on_change")
                              UI.end_frame
                              Input.__update_step

                              sp_u.focus!
                              step_ui.call(700.0, 500.0, keys: [:left])
                              r.assert_equal(4, sp_u.value, "Keyboard :left decrements Spinner value")
                              r.assert_equal(1, sp_val_hits, "Spinner keyboard step fires on_change")
                              UI.end_frame
                              Input.__update_step

                              tabs_u.focus!
                              step_ui.call(700.0, 500.0, keys: [:right])
                              r.assert_equal(1, tabs_u.selected_index, "Keyboard :right switches Tabs index")
                              UI.end_frame
                              Input.__update_step

                              # Cross-container RadioButton group exclusion + Enter trigger
                              rb2.focus!
                              step_ui.call(700.0, 500.0, keys: [:enter])
                              r.assert_equal(true, rb2.checked?, "RadioButton activates on Enter key")
                              r.assert_equal(false, rb1.checked?, "RadioButton unchecks same-group sibling in different HBox")
                              UI.end_frame
                              Input.__update_step

                              # Dropdown keyboard open -> down -> enter -> select
                              dd_u.focus!
                              step_ui.call(700.0, 500.0, keys: [:enter])
                              r.assert_equal(true, dd_u.popup_open?, "Dropdown opens popup on Enter")
                              UI.end_frame
                              Input.__update_step
                              step_ui.call(700.0, 500.0, keys: [:down])
                              UI.end_frame
                              Input.__update_step
                              step_ui.call(700.0, 500.0, keys: [:enter])
                              r.assert_equal(1, dd_u.selected_index, "Dropdown selects navigated item on Enter")
                              r.assert_equal(false, dd_u.popup_open?, "Dropdown closes popup after Enter confirm")
                              UI.end_frame
                              Input.__update_step

                              btn_u.focus!
                              step_ui.call(700.0, 500.0, keys: [:enter])
                              r.assert_equal(1, btn_clicks, "Button triggers click on Enter")
                              UI.end_frame
                              Input.__update_step
                              step_ui.call(700.0, 500.0, keys: [:escape])
                              r.assert_equal(1, cancel_hits, "Stage#on_cancel invokes on Escape")
                              UI.end_frame
                              Input.__update_step

                              # UI::Window width=/height= sync + title-bar-only drag + Z-sorted find_hit
                              win_t = UI::Window.new("WinT", 400, 100, width: 220, height: 140, resizable: true)
                              st.add(win_t)
                              win_t.width = 280
                              win_t.height = 180
                              r.assert_in_delta(280.0, win_t.body.width, 0.1, "UI::Window#width= syncs internal @body.width")
                              r.assert_in_delta(180.0 - win_t.instance_variable_get(:@header_h), win_t.body.height, 0.1, "UI::Window#height= syncs internal @body.height")

                              # Click body (y=160 inside 100..280, below header ~26) -> must NOT drag Window
                              st.update
                              win_t.on_pointer_down(450.0, 160.0)
                              r.assert_equal(false, win_t.dragging?, "Clicking UI::Window body does not start drag")
                              win_t.on_pointer_down(450.0, 110.0)
                              r.assert_equal(true, win_t.dragging?, "Clicking UI::Window title bar starts drag")
                              win_t.on_pointer_up(450.0, 110.0, true)

                              # Z-order find_hit on overlapping buttons
                              z_host = UI::Panel.new(500, 300, width: 200, height: 100, padding: 0)
                              zb_hi = UI::Button.new("Hi", 10, 10, width: 100, height: 40, z: 20.0)
                              zb_lo = UI::Button.new("Lo", 10, 10, width: 100, height: 40, z: 2.0)
                              z_host.add(zb_hi)
                              z_host.add(zb_lo)
                              st.add(z_host)
                              r.assert(z_host.find_hit(550.0, 330.0).equal?(zb_hi), "Widget#find_hit prioritizes higher z regardless of array order")

                              # UI::Theme#font accessor & fallback
                              custom_th = UI::Theme.new(:compact, font: :fake_font_obj)
                              r.assert_equal(:fake_font_obj, custom_th.font, "UI::Theme#font stores custom font option")

                              # IME composition preedit & accidental key protection in TextBox / Stage
                              tb2.max_length = 20
                              tb2.text = "Hello"
                              tb2.focus!
                              submit_hits = 0
                              tb2.on_submit { submit_hits += 1 }
                              Input.__begin_frame
                              Native::Input.set_ime_composition("にほんご", -1, -1)
                              r.assert_equal(4, Input.ime_cursor, "Input.ime_cursor resolves -1 to UTF-8 char end")
                              r.assert_equal(0, Input.ime_length, "Input.ime_length clamps -1 to 0")

                              Native::Input.set_ime_composition("にほんご", 0, 2)
                              r.assert_equal("にほんご", Input.ime_text, "Input.ime_text reads C composition text")
                              r.assert_equal(0, Input.ime_cursor, "Input.ime_cursor reads composition cursor")
                              r.assert_equal(2, Input.ime_length, "Input.ime_length reads composition clause length")
                              r.assert_equal(true, Input.ime_composing?, "Input.ime_composing? is true during composition")

                              step_ui.call(700.0, 500.0, keys: [:backspace, :enter, :escape, :tab])
                              r.assert_equal("にほんご", tb2.ime_text, "TextBox caches active @ime_text")
                              r.assert_equal("Hello", tb2.text, "IME composition blocks accidental Backspace on committed text")
                              r.assert_equal(0, submit_hits, "IME composition blocks accidental Enter submit")
                              r.assert(st.focused_widget.equal?(tb2), "IME composition blocks accidental Tab/Escape focus loss")
                              UI.end_frame
                              Input.__update_step

                              # Commit frame: clearing composition + receiving committed chars + Enter same frame must NOT blur/submit
                              Native::Input.set_ime_composition("", 0, 0)
                              step_ui.call(700.0, 500.0, keys: [:enter], chars: ["日", "本"])
                              r.assert_equal("日本Hello", tb2.text, "Committed IME chars insert at caret even on commit frame")
                              r.assert_equal(0, submit_hits, "Same-frame IME commit Enter does not falsely submit TextBox")
                              r.assert(st.focused_widget.equal?(tb2), "TextBox keeps focus on IME commit frame")
                              UI.end_frame
                              Input.__update_step

                              # Clear IME activity flag (as zen__input_end_frame does between frames) and verify Enter submits normally next frame
                              Input.__begin_frame
                              Input.set_ime_position(-1, -1)
                              r.assert_equal(false, Input.ime_composing?, "set_ime_position(-1, -1) clears IME composing flag")
                              step_ui.call(700.0, 500.0, keys: [:enter])
                              r.assert_equal(1, submit_hits, "Enter submits TextBox normally on frame after IME commit")
                              UI.end_frame
                              Input.__update_step
                              Input.set_ime_position(-1, -1)
                            end
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    Input.cancel_touches
    Input.__begin_frame
    UI.begin_frame
    UI.end_frame

    # 34. Browser IDBFS/localStorage/download fallbacks & Input.pasted? on non-Wasm
    Browser.sync_fs
    r.assert_equal(nil, Browser.storage_get("zenoo_test_key"), "Browser.storage_get returns nil on non-Wasm")
    r.assert_equal(false, Browser.storage_set("zenoo_test_key", "val"), "Browser.storage_set returns false on non-Wasm")
    Browser.storage_remove("zenoo_test_key")
    Browser.storage_clear
    r.assert_equal(false, Browser.download("hello", filename: "test.txt"), "Browser.download returns false on non-Wasm")
    r.assert_equal(false, Browser.download_file("nonexistent_dummy.txt"), "Browser.download_file returns false on non-Wasm")
    r.assert_equal(false, Input.pasted?, "Input.pasted? returns false when Ctrl/Cmd+V is not pressed")

    r.summary
  end

  def self.test_tilemap_and_collider_debug_bugs
    r = Runner.new("Tilemap/ColliderDebug")

    # 1. Tilemap#remove_layer (name, index, negative index, missing, size recalculation)
    tm = Tilemap.new([], tile_width: 16, tile_height: 16)
    tm.add_layer(:ground, [[1, 1], [1, 1]])
    tm.add_layer(:walls, [[nil, 2, nil], [nil, nil, nil], [nil, nil, nil]], solid: true)
    tm.add_layer(:overlay, [[3]])
    r.assert_equal(3, tm.cols, "Tilemap cols reflects widest layer before remove_layer")
    r.assert_equal(3, tm.rows, "Tilemap rows reflects tallest layer before remove_layer")

    r.assert_equal(nil, tm.remove_layer(:nonexistent), "Tilemap#remove_layer returns nil for unknown name")
    r.assert_equal(nil, tm.remove_layer(99), "Tilemap#remove_layer returns nil for out-of-range index")
    r.assert_equal(nil, tm.remove_layer(-99), "Tilemap#remove_layer returns nil for negative out-of-range index")

    removed_ov = tm.remove_layer(-1)
    r.assert(removed_ov && removed_ov.name == :overlay, "Tilemap#remove_layer(-1) removes last layer")
    r.assert_equal(nil, tm.layer(:overlay), "Removed layer is no longer accessible by name")

    removed_w = tm.remove_layer(:walls)
    r.assert(removed_w && removed_w.name == :walls, "Tilemap#remove_layer(:walls) removes named layer")
    r.assert_equal(2, tm.cols, "Tilemap#remove_layer recalculates cols")
    r.assert_equal(2, tm.rows, "Tilemap#remove_layer recalculates rows")

    # 2. Tilemap#solid_cell? and height_cell skip invisible layers
    tm_vis = Tilemap.new([], tile_width: 16, tile_height: 16)
    ly_floor = tm_vis.add_layer(:floor, [[1, 1]], solid: false, height: 0.0)
    ly_wall = tm_vis.add_layer(:wall, [[2, nil]], solid: true, height: 32.0)
    r.assert_equal(true, tm_vis.solid_cell?(0, 0), "solid_cell? is true when solid layer is visible")
    r.assert_in_delta(32.0, tm_vis.height_cell(0, 0), 0.01, "height_cell returns visible layer height")

    ly_wall.visible = false
    r.assert_equal(false, tm_vis.solid_cell?(0, 0), "solid_cell? skips invisible layer")
    r.assert_in_delta(0.0, tm_vis.height_cell(0, 0), 0.01, "height_cell skips invisible layer")

    ly_wall.visible = true
    r.assert_equal(true, tm_vis.solid_cell?(0, 0), "solid_cell? re-enables when layer becomes visible")
    r.assert_equal(true, ly_floor.visible, "floor layer remains visible")

    # 3. Tilemap#collide? supports altitude: and step_tolerance: for Shape and hierarchical Sprite
    tm_alt = Tilemap.new([], tile_width: 16, tile_height: 16)
    tm_alt.add_layer(:plateau, [[1, nil]], solid: false, height: 20.0)

    shape_probe = Collision::Circle.new(8, 8, 4)
    r.assert_equal(false, tm_alt.collide?(shape_probe), "collide? without altitude ignores non-solid elevation layer")
    r.assert_equal(true, tm_alt.collide?(shape_probe, altitude: 0.0), "collide?(altitude: 0.0) treats higher elevation as wall")
    r.assert_equal(false, tm_alt.collide?(shape_probe, altitude: 18.0, step_tolerance: 2.0), "collide? respects step_tolerance")
    r.assert_equal(false, tm_alt.collide?(shape_probe, altitude: 20.0), "collide?(altitude: 20.0) allows walking at plateau height")

    h_sp_alt = Sprite.new(8, 8)
    h_sp_alt.set_collider(:circle, radius: 4)
    r.assert_equal(false, tm_alt.collide?(h_sp_alt, altitude: 20.0), "collide? on Sprite passes plateau when altitude >= height")
    r.assert_equal(true, tm_alt.collide?(h_sp_alt, altitude: 0.0), "collide? on Sprite checks collider with altitude:")

    # 4. Tilemap#draw(z:) preserves relative layer @z offsets
    tm_z = Tilemap.new([], tile_width: 16, tile_height: 16)
    ly_a = tm_z.add_layer(:a, [[1]], z: 5.0)
    ly_b = tm_z.add_layer(:b, [[1]], z: 12.0)
    seen_layer_zs = []
    ly_a.define_singleton_method(:draw) { |x: nil, y: nil, z: nil, camera: nil| seen_layer_zs << [:a, z] }
    ly_b.define_singleton_method(:draw) { |x: nil, y: nil, z: nil, camera: nil| seen_layer_zs << [:b, z] }
    tm_z.draw(z: 100.0)
    r.assert_equal([[:a, 105.0], [:b, 112.0]], seen_layer_zs, "Tilemap#draw(z: 100) adds each layer.z offset")
    seen_layer_zs.clear
    tm_z.draw
    r.assert_equal([[:a, nil], [:b, nil]], seen_layer_zs, "Tilemap#draw without z: passes nil to layers")

    # 5. Collision::Shape#draw_debug, Sprite#draw_collider, Sprite.draw_colliders
    draw_calls = []
    with_stubbed_singleton_method(Window, :draw_circle, ->(*args, **kw) { draw_calls << [:circle, args, kw] }) do
      with_stubbed_singleton_method(Window, :draw_rect, ->(*args, **kw) { draw_calls << [:rect, args, kw] }) do
        with_stubbed_singleton_method(Window, :draw_triangle, ->(*args, **kw) { draw_calls << [:triangle, args, kw] }) do
          with_stubbed_singleton_method(Window, :draw_line, ->(*args, **kw) { draw_calls << [:line, args, kw] }) do
            # True circle & ellipse
            c_true = Collision::Circle.new(10, 20, 15)
            c_true.draw_debug(z: 3.0)
            c_ell = Collision::Circle.new(30, 40, 10, 20, angle: 45, scale_x: 2.0, scale_y: 0.5)
            c_ell.draw_debug(camera: false)
            r.assert_equal(:circle, draw_calls[0][0], "Circle#draw_debug calls Window.draw_circle")
            r.assert_in_delta(15.0, draw_calls[0][1][2], 0.01, "True circle rx == 15")
            r.assert_in_delta(3.0, draw_calls[0][2][:z], 0.01, "Circle#draw_debug forwards z:")
            r.assert_in_delta(20.0, draw_calls[1][1][2], 0.01, "Ellipse rx applies scale_x")
            r.assert_in_delta(10.0, draw_calls[1][1][3], 0.01, "Ellipse ry applies scale_y")
            r.assert_equal(false, draw_calls[1][2][:camera], "Circle#draw_debug forwards camera:")

            # Uniform Rounded Rect (Window.draw_rect) & Non-uniform Rounded Rect (Window.draw_path)
            draw_calls.clear
            r_round = Collision::Rect.new(80, 90, 40, 20, radius: 6, angle: 30, scale_x: 2.0, scale_y: 2.0)
            r_round.draw_debug
            r.assert_equal(:rect, draw_calls[0][0], "Uniform Rect#draw_debug calls Window.draw_rect")
            r.assert_in_delta(80.0, draw_calls[0][1][2], 0.01, "Uniform Rect#draw_debug applies scale_x to width")
            r.assert_in_delta(40.0, draw_calls[0][1][3], 0.01, "Uniform Rect#draw_debug applies scale_y to height")
            r.assert_in_delta(12.0, draw_calls[0][2][:radius], 0.01, "Uniform Rect#draw_debug scales corner radius")
            r.assert_equal(:center, draw_calls[0][2][:pivot], "Uniform Rect#draw_debug rotates around :center")

            draw_calls.clear
            r_skew_round = Collision::Rect.new(80, 90, 40, 20, radius: 6, angle: 30, scale_x: 2.0, scale_y: 1.5)
            r_skew_round.draw_debug(camera: false, z: 4.0)
            r.assert(draw_calls.any? { |c| c[0] == :triangle }, "Non-uniform rounded Rect#draw_debug draws fill triangles")
            r.assert(draw_calls.any? { |c| c[0] == :line }, "Non-uniform rounded Rect#draw_debug draws border lines")
            r.assert_equal(false, draw_calls[0][2][:camera], "Non-uniform rounded Rect#draw_debug forwards camera:")
            r.assert_in_delta(4.0, draw_calls[0][2][:z], 0.01, "Non-uniform rounded Rect#draw_debug forwards z:")

            # Polygon (quad -> 2 triangles + 4 lines)
            draw_calls.clear
            poly = Collision::Polygon.new([[0, 0], [20, 0], [20, 10], [0, 10]], x: 50, y: 50)
            poly.draw_debug
            tri_cnt = draw_calls.count { |c| c[0] == :triangle }
            line_cnt = draw_calls.count { |c| c[0] == :line }
            r.assert_equal(2, tri_cnt, "Quad Polygon#draw_debug draws 2 fill triangles")
            r.assert_equal(4, line_cnt, "Quad Polygon#draw_debug draws 4 border lines")

            # Point
            draw_calls.clear
            pt = Collision::Point.new(12, 34)
            pt.draw_debug(border_color: :yellow)
            r.assert_equal(:circle, draw_calls[0][0], "Point#draw_debug draws small circle marker")
            r.assert_equal(:yellow, draw_calls[0][2][:color], "Point#draw_debug prefers border_color")

            # Sprite#draw_collider (z, camera, vanished) & Sprite.draw_colliders
            draw_calls.clear
            sp_par = Sprite.new(50, 50, nil, z: 10.0, camera: false)
            sp_par.set_collider(:circle, radius: 12)
            sp_van = Sprite.new(0, 0)
            sp_van.set_collider(:point)
            sp_van.vanish
            r.assert_equal(false, sp_van.respond_to?(:vanish!), "Sprite#vanish! is removed")

            sp_par.draw_collider
            r.assert_equal(1, draw_calls.length, "draw_collider draws self")
            r.assert_in_delta(10.0, draw_calls[0][2][:z], 0.01, "draw_collider uses z by default")
            r.assert_equal(false, draw_calls[0][2][:camera], "draw_collider uses camera by default")

            draw_calls.clear
            Sprite.draw_colliders([sp_par, sp_van])
            r.assert_equal(1, draw_calls.length, "Sprite.draw_colliders draws active sprite and skips vanished sprite")
          end
        end
      end
    end

    r.summary
  end

  def self.test_scene_transition_bugs
    r = Runner.new("Scene Transitions")

    prev_cam = Window.camera
    prev_bg = Window.bg_color
    Scene.clear
    Input.cancel_touches

    # 1. pause / enter / leave / resume hook order and Scene.pop(result)
    events = []
    resumed_vals = []
    cls_parent = Class.new(Scene) do
      define_method(:enter) { events << :p_enter }
      define_method(:pause) { events << :p_pause }
      define_method(:leave) { events << :p_leave }
      define_method(:resume) { |res = :_omitted| events << :p_resume; resumed_vals << res }
    end
    cls_child = Class.new(Scene) do
      define_method(:enter) { events << :c_enter }
      define_method(:leave) { events << :c_leave }
    end

    s_parent = cls_parent.new
    s_child = cls_child.new
    Scene.change(s_parent)
    Scene.call
    r.assert_equal([:p_enter], events, "Initial Scene.change calls enter")

    Scene.push(s_child)
    Scene.call
    r.assert_equal([:p_enter, :p_pause, :c_enter], events, "Scene.push calls prev#pause before new#enter")

    Scene.pop(:confirmed)
    Scene.call
    r.assert_equal([:p_enter, :p_pause, :c_enter, :c_leave, :p_resume], events, "Scene.pop calls top#leave before below#resume")
    r.assert_equal([:confirmed], resumed_vals, "Scene.pop(:confirmed) passes :confirmed to resume")

    # Explicit false and explicit nil are forwarded as 1-arg resume(result)
    [false, nil].each do |val|
      Scene.push(cls_child.new)
      Scene.call
      Scene.pop(val)
      Scene.call
    end
    r.assert_equal([:confirmed, false, nil], resumed_vals, "Scene.pop(false) and Scene.pop(nil) forward explicit values")

    # Omitted result calls 0-arg resume (compatible with zero-arg def resume overrides)
    zero_arg_resumed = 0
    cls_zero_arg = Class.new(Scene) do
      define_method(:resume) { zero_arg_resumed += 1 }
    end
    Scene.clear
    Scene.change(cls_zero_arg.new)
    Scene.call
    Scene.push(Scene.new)
    Scene.call
    Scene.pop
    Scene.call
    r.assert_equal(1, zero_arg_resumed, "Scene.pop without result invokes 0-arg resume without ArgumentError")

    # Scene.pop(fade: 2) keyword-only call works cleanly & base Scene without resume override accepts Scene.pop(:ok)
    Scene.clear
    Scene.change(Scene.new)
    Scene.call
    Scene.push(Scene.new)
    Scene.call
    Scene.pop(:ok)
    Scene.call
    r.assert_equal(1, Scene.size, "Base Scene without custom resume accepts Scene.pop(:ok)")

    Scene.push(Scene.new)
    Scene.call
    Scene.pop(fade: 2)
    Scene.call # starts fade-out (half=1f)
    r.assert_equal(true, Scene.transitioning?, "Scene.pop(fade: 2) keyword-only call enters transitioning state")
    Scene.call # finishes fade-out -> pops
    r.assert_equal(1, Scene.size, "Scene.pop(fade: 2) pops top scene after fade-out")
    Scene.call # finish fade-in

    # Faded Scene.pop(:faded, fade: 2) forwards result after fade-out completes
    resumed_vals.clear
    Scene.clear
    Scene.change(cls_parent.new)
    Scene.call
    Scene.push(cls_child.new)
    Scene.call
    Scene.pop(:faded, fade: 2)
    Scene.call # starts fade-out (half=1f)
    Scene.call # finishes fade-out -> pops and calls resume(:faded)
    r.assert_equal([:faded], resumed_vals, "Faded Scene.pop(:faded, fade: 2) passes :faded on completion")
    Scene.call # finish fade-in

    # 2. Scene.change resets Window.camera only when replacing existing scenes, preserves Window.bg_color, and keeps camera set inside enter
    Scene.clear
    pre_cam = Camera.new(x: 111.0, y: 222.0)
    Window.camera = pre_cam
    Window.bg_color = :blue
    Scene.change(Scene.new)
    Scene.call
    r.assert(Window.camera.equal?(pre_cam), "Initial Scene.change before any scene keeps pre-configured Window.camera")

    cam_in_enter = Camera.new(x: 333.0, y: 444.0)
    cls_with_cam = Class.new(Scene) do
      define_method(:enter) { Window.camera = cam_in_enter }
    end
    Scene.change(Scene.new)
    Scene.call
    r.assert_equal(nil, Window.camera, "Scene.change resets Window.camera to nil when leaving previous scene")
    r.assert_equal(Color::BLUE, Window.bg_color, "Scene.change preserves Window.bg_color")

    Scene.change(cls_with_cam.new)
    Scene.call
    r.assert(Window.camera.equal?(cam_in_enter), "Camera set in new Scene#enter is preserved (reset happens before enter)")

    # 3. Transitions (immediate and fade start) call Input.cancel_touches
    Input.cancel_touches
    Native::Input.push_touch(901, 0, 100.0, 120.0)
    Input.__begin_frame
    r.assert_equal(1, Input.touches.length, "Active touch present before Scene.push")
    Scene.push(Scene.new)
    Scene.call
    r.assert_equal(0, Input.touches.length, "Scene.push cancels active touches")

    Native::Input.push_touch(902, 0, 150.0, 160.0)
    Input.__begin_frame
    r.assert_equal(1, Input.touches.length, "Active touch present before faded Scene.pop")
    Scene.pop(fade: 4)
    Scene.call # starts fade-out
    r.assert_equal(0, Input.touches.length, "Faded Scene transition cancels active touches on fade start")

    Scene.clear
    Window.camera = prev_cam
    Window.bg_color = prev_bg
    Input.cancel_touches

    r.summary
  end

  def self.test_tilemap_physics_integration
    r = Runner.new("Tilemap + Physics Integration")

    # 3x3 map (32x32 tiles): row 2 is solid floor, col 2 is solid right wall
    tm = Tilemap.new([], tile_width: 32, tile_height: 32)
    tm.set_tile(1, solid: true)
    tm.add_layer(:ground, [
      [-1, -1,  1],
      [-1, -1,  1],
      [ 1,  1,  1]
    ])

    # 1. Tilemap#penetration / Sprite#penetration / Shape#penetration / Collision.penetration
    probe = Sprite.new(32, 60, nil, width: 16, height: 16)
    probe.set_collider(:rect, width: 16, height: 16)

    hit_tm = tm.penetration(probe)
    r.assert(hit_tm.is_a?(Collision::Hit), "Tilemap#penetration returns Collision::Hit on contact")
    r.assert_in_delta(0.0, hit_tm.normal_x, 0.001, "Ghost edge skipped: floor normal_x is 0")
    r.assert_in_delta(-1.0, hit_tm.normal_y, 0.001, "Ghost edge skipped: floor normal_y is -1")
    r.assert_in_delta(4.0, hit_tm.depth, 0.001, "Tilemap#penetration depth is 4.0")

    hit_sp = tm.penetration(probe)
    r.assert(hit_sp.is_a?(Collision::Hit) && hit_sp.normal_y < -0.9, "Tilemap#penetration(Sprite) returns Hit")

    hit_sh = tm.penetration(probe.collider)
    r.assert(hit_sh.is_a?(Collision::Hit) && hit_sh.normal_y < -0.9, "Tilemap#penetration(Shape) returns Hit")

    # Standalone sprite penetration
    single_sp = Sprite.new(32, 60, nil, width: 16, height: 16)
    single_sp.set_collider(:rect, width: 16, height: 16)
    hit_single = tm.penetration(single_sp)
    r.assert(hit_single.is_a?(Collision::Hit) && hit_single.normal_y < -0.9, "Tilemap#penetration(Sprite) checks standalone sprite collider")

    # Non-contact returns nil
    air_sp = Sprite.new(16, 16, nil, width: 16, height: 16)
    air_sp.set_collider(:rect, width: 16, height: 16)
    r.assert_equal(nil, tm.penetration(air_sp), "Tilemap#penetration returns nil when not colliding")
    r.assert_equal(nil, tm.resolve_collision(air_sp), "Tilemap#resolve_collision returns nil when not colliding")

    # 2. Tilemap#resolve_collision & Sprite#push_out_of return Collision::Hit
    res_hit = tm.resolve_collision(probe)
    r.assert(res_hit.is_a?(Collision::Hit), "Tilemap#resolve_collision returns Collision::Hit")
    r.assert_in_delta(56.0, probe.y, 0.001, "Tilemap#resolve_collision pushes sprite up to y=56")

    probe2 = Sprite.new(32, 60, nil, width: 16, height: 16)
    probe2.set_collider(:rect, width: 16, height: 16)
    push_hit = tm.resolve_collision(probe2)
    r.assert(push_hit.is_a?(Collision::Hit), "Tilemap#resolve_collision returns Collision::Hit")

    # 3. PhysicsSprite#resolve_tilemap: bounce & friction
    ball = PhysicsSprite.new(32.0, 58.0, nil, width: 16, height: 16, vy: 5.0, restitution: 0.8, friction: 0.5)
    ball.set_collider(:circle, radius: 8.0)
    res_bounce = ball.resolve_tilemap(tm)
    r.assert(res_bounce.is_a?(Physics::Response), "PhysicsSprite#resolve_tilemap returns Physics::Response")
    r.assert(res_bounce.hit.is_a?(Collision::Hit), "Response#hit contains combined Collision::Hit")
    r.assert_in_delta(56.0, ball.y, 0.001, "Ball pushed out of floor to y=56")
    r.assert(ball.vy < -3.5, "Ball bounces upward (vy=#{ball.vy})")

    # Horizontal friction on floor
    slider = PhysicsSprite.new(32.0, 58.0, nil, width: 16, height: 16, vx: 6.0, vy: 2.0, restitution: 0.0, friction: 0.8)
    slider.set_collider(:rect, width: 16, height: 16)
    slider.resolve_tilemap(tm)
    r.assert(slider.vx < 6.0, "Horizontal velocity decreases due to tilemap friction (vx=#{slider.vx})")

    # 4. Corner simultaneous contact (floor + right wall)
    corner_ball = PhysicsSprite.new(58.0, 58.0, nil, width: 16, height: 16, vx: 4.0, vy: 4.0, restitution: 0.6, friction: 0.0)
    corner_ball.set_collider(:circle, radius: 8.0)
    res_corner = Physics.resolve_tilemap(corner_ball, tm)
    r.assert(res_corner.is_a?(Physics::Response), "Corner contact returns Response")
    r.assert(corner_ball.x <= 56.001 && corner_ball.y <= 56.001, "Corner contact pushes out in both X and Y")
    r.assert(corner_ball.vx < 0.0 && corner_ball.vy < 0.0, "Corner contact bounces both vx and vy")

    # 5. Wide box across adjacent floor tiles does NOT trigger false overhang rotation
    wide_box = PhysicsSprite.new(32.0, 58.0, nil, width: 40, height: 16, vy: 1.0, restitution: 0.0, friction: 0.5)
    wide_box.set_collider(:rect, width: 40, height: 16)
    wide_box.resolve_tilemap(tm)
    r.assert_in_delta(0.0, wide_box.omega, 0.01, "Wide box straddling adjacent floor tiles does not overhang-rotate")

    # 6. Box overhanging off edge of a single floor tile rotates naturally
    tm_edge = Tilemap.new([], tile_width: 32, tile_height: 32)
    tm_edge.set_tile(1, solid: true)
    tm_edge.add_layer(:ground, [
      [-1, -1, -1],
      [-1,  1, -1]
    ])
    edge_box = PhysicsSprite.new(66.0, 26.0, nil, width: 20, height: 16, vy: 2.0, restitution: 0.0, friction: 0.5)
    edge_box.set_collider(:rect, width: 20, height: 16)
    edge_box.resolve_tilemap(tm_edge)
    r.assert(edge_box.omega > 0.1, "Box overhanging edge tile rotates clockwise (omega=#{edge_box.omega})")

    # 7. Elevation (altitude:) collision and non-contact nil
    tm_elev = Tilemap.new([], tile_width: 32, tile_height: 32)
    tm_elev.set_tile(2, height: 20.0)
    tm_elev.add_layer(:ground, [[-1, 2]])
    elev_ps = PhysicsSprite.new(26.0, 16.0, nil, width: 16, height: 16, vx: 4.0, restitution: 0.5)
    elev_ps.set_collider(:rect, width: 16, height: 16)
    res_elev = elev_ps.resolve_tilemap(tm_elev, altitude: 0.0)
    r.assert(res_elev.is_a?(Physics::Response) && elev_ps.vx < 0.0, "resolve_tilemap bounces off elevated tile when altitude is lower")
    r.assert_equal(nil, elev_ps.resolve_tilemap(tm_elev, altitude: 25.0), "resolve_tilemap ignores lower tile when altitude is higher")

    r.assert_equal(nil, Physics.resolve_tilemap(air_sp, tm), "Physics.resolve_tilemap returns nil for non-PhysicsSprite")
    r.assert_equal(nil, ball.resolve_tilemap(tm), "resolve_tilemap returns nil when separated after bounce")

    r.summary
  end

  def self.test_audit_fixes
    r = Runner.new("Audit Fixes")

    # 1. Collision.check supports standalone Sprite and Tilemap
    h_sp_chk = Sprite.new(120, 100)
    h_sp_chk.set_collider(:circle, radius: 10)
    target = Sprite.new(125, 100)
    target.set_collider(:circle, radius: 10)
    r.assert_equal(true, Collision.check(h_sp_chk, target), "Collision.check detects sprite collider")

    tm_c = Tilemap.new([], tile_width: 32, tile_height: 32)
    tm_c.set_tile(1, solid: true)
    tm_c.add_layer(:walls, [[1, -1]])
    sp_tm_c = Sprite.new(32, 32)
    sp_tm_c.set_collider(:circle, radius: 8)
    r.assert_equal(true, tm_c.collide?(sp_tm_c), "Tilemap#collide? supports Sprite")

    # Tilemap#resolve_collision supports standalone Sprite
    hit_tm_sp = tm_c.resolve_collision(sp_tm_c)
    r.assert(hit_tm_sp.is_a?(Collision::Hit), "Tilemap#resolve_collision pushes Sprite")
    r.assert_equal(false, tm_c.collide?(sp_tm_c), "Sprite separated from Tilemap after resolve_collision")

    # Tilemap::Layer#copy_cell preserves flip/rotation flags
    tm_copy = Tilemap.new([], tile_width: 16, tile_height: 16)
    ly = tm_copy.add_layer(:base, [[Tilemap.tile(3, flip_h: true, rotate: 90), nil]])
    ly.copy_cell(0, 0, 1, 0)
    r.assert_equal(ly.raw_at(0, 0), ly.raw_at(1, 0), "Layer#copy_cell preserves flip/rotation bit flags")
    r.assert_equal(3, ly[1, 0], "Layer#[1, 0] still returns plain tile ID 3")

    # 2. Physics.constrain_* respects anchor and scale
    tl_body = PhysicsSprite.new(100.0, 100.0, nil, width: 20, height: 20, anchor: :top_left, mass: 1.0)
    tl_body.set_collider(:rect, width: 20, height: 20)
    r.assert_in_delta(110.0, Physics.body_com_x(tl_body), 0.001, "Physics uses collider center_x for :top_left anchor")
    Physics.constrain_point(tl_body, 150.0, 110.0, stiffness: 1.0)
    r.assert_in_delta(150.0, tl_body.collider.center_x, 0.01, "Physics.constrain_point pulls collider center to target")

    c_body = PhysicsSprite.new(220.0, 200.0, nil, width: 10, height: 10, mass: 1.0)
    c_body.set_collider(:circle, radius: 5)
    Physics.constrain_pin(c_body, [240.0, 200.0])
    r.assert_in_delta(240.0, c_body.collider.center_x, 0.01, "Physics.constrain_pin updates body position")

    # 3. VirtualPad relative presets, show_guide default false, and right stick action map integration
    vpad_sg = VirtualPad.split_gesture
    r.assert_equal(nil, vpad_sg.gestures[0].guide_text, "VirtualPad.split_gesture defaults to show_guide: false")
    vpad_oh = VirtualPad.one_hand(show_guide: true)
    r.assert(vpad_oh.gestures[0].guide_text.is_a?(String) && !vpad_oh.gestures[0].guide_text.empty?, "VirtualPad.one_hand(show_guide: true) sets guide_text")
    vpad_gp = VirtualPad.gamepad
    r.assert_equal(true, vpad_gp.buttons[0].relative, "VirtualPad.gamepad uses relative: true")
    r.assert(vpad_gp.buttons[0].screen_x(800) < 800 && vpad_gp.buttons[0].screen_x(800) > 400, "Relative button scales with screen width")

    Input.define_action(:aim_right_act, axes: [[:right_x, :positive, 0.5]])
    Input.inject_right_vector(0.8, 0.0)
    r.assert(Input.action_strength(:aim_right_act) > 0.5, "Input.action_strength integrates VirtualPad right stick")
    r.assert_equal(true, Input.action_pressed?(:aim_right_act), "Input.action_pressed? integrates VirtualPad right stick")
    Input.inject_right_vector(0.0, 0.0)
    Input.vibrate_gamepad(0.5, 0.5, 6, 0)

    # 4. Sound#dispose & SoundEffect wave: keyword
    se_w = SoundEffect.tone(440, 0.02, wave: :square)
    se_s = SoundEffect.sweep(220, 440, 0.02, wave: :triangle)
    r.assert_equal(false, se_w.disposed?, "Sound starts non-disposed")
    se_w.dispose
    r.assert_equal(true, se_w.disposed?, "Sound#dispose marks sound disposed")
    se_w.play
    se_w.stop
    se_s.dispose

    # 5. Tween#value(dur, from:, to:), yoyo(0)/yoyo(1), parallel
    vals = []
    tw_v = Tween.new(Sprite.new(0, 0))
    tw_v.value(4, from: 0.0, to: 10.0) { |v| vals << v }
    4.times { tw_v.update }
    r.assert_equal(true, tw_v.completed?, "Tween#value(dur, from:, to:) completes in 4 frames")
    r.assert_in_delta(10.0, vals.last, 0.001, "Tween#value reaches target value")

    sp_y0 = Sprite.new(0, 0)
    sp_y0.tween.to(4, x: 40).yoyo(0)
    4.times { sp_y0.update }
    r.assert_in_delta(40.0, sp_y0.x, 0.001, "Tween#yoyo(0) finishes after forward pass without reversing")
    r.assert_equal(0, sp_y0.tweens.length, "Tween#yoyo(0) completes and cleans up")

    sp_y1 = Sprite.new(0, 0)
    sp_y1.tween.to(4, x: 40).yoyo(1)
    4.times { sp_y1.update }
    r.assert_in_delta(40.0, sp_y1.x, 0.001, "Tween#yoyo(1) reaches peak at 4 frames")
    4.times { sp_y1.update }
    r.assert_in_delta(0.0, sp_y1.x, 0.001, "Tween#yoyo(1) returns to start after 1 round-trip")
    r.assert_equal(0, sp_y1.tweens.length, "Tween#yoyo(1) completes after 1 round-trip")

    sp_par = Sprite.new(0, 0)
    sp_par.tween.parallel do |p|
      p.to(4, x: 100)
      p.to(4, y: 50)
    end
    4.times { sp_par.update }
    r.assert_in_delta(100.0, sp_par.x, 0.001, "Tween#parallel updates x concurrently")
    r.assert_in_delta(50.0, sp_par.y, 0.001, "Tween#parallel updates y concurrently")
    r.assert_equal(0, sp_par.tweens.length, "Tween#parallel completes when all sub-tweens finish")

    r.summary
  end

  def self.test_collision_improvements
    r = Runner.new("Collision Improvements")

    # 1. Sprite#set_collider at: support across shapes (pure geometric Shape)
    sp_host = Sprite.new(100, 200, nil, width: 40, height: 40)
    sh_c = Sprite.new(100, 200, nil, width: 40, height: 40).set_collider(:circle, radius: 10, at: :bottom_center).collider
    sh_r = Sprite.new(100, 200, nil, width: 40, height: 40).set_collider(:rect, width: 10, height: 10, at: :top_left).collider
    sh_pt = Sprite.new(100, 200, nil, width: 40, height: 40).set_collider(:point, at: :top_right).collider
    sh_pg = Sprite.new(100, 200, nil, width: 40, height: 40).set_collider(:polygon, vertices: [[-5, -5], [5, -5], [0, 5]], at: :center_left).collider
    r.assert_in_delta(220.0, sh_c.center_y, 0.001, "Sprite#set_collider(:circle, at:) positions center_y")
    r.assert_in_delta(80.0, sh_r.center_x, 0.001, "Sprite#set_collider(:rect, at:) positions center_x")
    r.assert_in_delta(120.0, sh_pt.center_x, 0.001, "Sprite#set_collider(:point, at:) positions center_x")
    r.assert_in_delta(80.0, sh_pg.center_x, 0.001, "Sprite#set_collider(:polygon, at:) positions center_x")

    # 2. Polygon preserves input vertex coordinates (no forced origin shift)
    world_tri = Collision.polygon([[100, 100], [200, 100], [150, 200]])
    r.assert_in_delta(150.0, world_tri.center_x, 0.01, "Polygon keeps vertex x coordinates without shifting to 0")
    r.assert_in_delta(133.333, world_tri.center_y, 0.01, "Polygon keeps vertex y coordinates without shifting to 0")

    sp_poly_host = Sprite.new(100, 100, nil, width: 20, height: 20)
    sp_poly_host.set_collider(:polygon, vertices: [[20, -10], [60, 0], [20, 10]])
    r.assert_in_delta(133.333, sp_poly_host.collider.center_x, 0.01, "Sprite Polygon keeps offset vertices at x=+20..+60")

    # 3. Standalone Shape#center_x= / center_y= / set_center
    sh_solo = Collision.circle(100, 100, 10)
    sh_solo.center_x = 140.0
    sh_solo.center_y = 120.0
    r.assert_in_delta(140.0, sh_solo.center_x, 0.01, "Shape#center_x= updates center_x accurately")
    r.assert_in_delta(120.0, sh_solo.center_y, 0.01, "Shape#center_y= updates center_y accurately")
    sh_solo.set_center(80.0, 90.0)
    r.assert_in_delta(80.0, sh_solo.center_x, 0.01, "Shape#set_center updates center_x")
    r.assert_in_delta(90.0, sh_solo.center_y, 0.01, "Shape#set_center updates center_y")

    # 3b. Sprite draw_offset_x/y resets at update start and composes with Animator
    do_sp = Sprite.new(50, 60)
    do_sp.draw_offset_x = 12.0
    do_sp.draw_offset_y = -4.0
    do_sp.update
    r.assert_in_delta(0.0, do_sp.draw_offset_x, 0.001, "Sprite#update clears draw_offset_x to 0.0")
    r.assert_in_delta(0.0, do_sp.draw_offset_y, 0.001, "Sprite#update clears draw_offset_y to 0.0")
    do_sp.add_animation(:bob, [nil, nil], wait: 1, offset_x: [5.0, 9.0], offset_y: [2.0, -3.0])
    do_sp.play_animation(:bob)
    r.assert_in_delta(5.0, do_sp.draw_offset_x, 0.001, "Animator#play_animation applies initial offset_x to draw_offset_x")
    r.assert_equal(true, do_sp.playing_animation?, "Sprite#playing_animation? returns true while playing")
    r.assert_equal(true, do_sp.playing_animation?(:bob), "Sprite#playing_animation?(:bob) returns true for active animation")
    r.assert_equal(false, do_sp.playing_animation?(:other), "Sprite#playing_animation?(:other) returns false for inactive animation")
    r.assert_equal(false, do_sp.respond_to?(:play), "Sprite#play alias is removed")
    r.assert_equal(false, do_sp.respond_to?(:playing?), "Sprite#playing? alias is removed")
    do_sp.update
    r.assert_in_delta(9.0, do_sp.draw_offset_x, 0.001, "Animator hook applies frame offset_x after update reset")
    r.assert_in_delta(-3.0, do_sp.draw_offset_y, 0.001, "Animator hook applies frame offset_y after update reset")
    do_sp.draw_offset_x += 3.0
    r.assert_in_delta(12.0, do_sp.draw_offset_x, 0.001, "User draw_offset_x += composes with Animator offset")
    do_sp.stop_animation
    r.assert_in_delta(3.0, do_sp.draw_offset_x, 0.001, "Animator#stop_animation removes only its applied offset")
    r.assert_equal(false, do_sp.playing_animation?, "Sprite#playing_animation? returns false after stop_animation")

    # 3c. Sprite subclass user ivars do not collide with @__zen_* internals
    sub_cls = Class.new(Sprite) do
      def set_user_ivars
        @x = "user_x"
        @y = "user_y"
        @color = :user_color
        @width = 999
        @parent = :user_parent
        @children = :user_children
        @collider_shape = :user_col
      end
      def user_snapshot
        [@x, @y, @color, @width, @parent, @children, @collider_shape]
      end
    end
    sub_sp = sub_cls.new(10, 20, nil, width: 32, height: 24)
    sub_sp.color = :red
    sub_sp.set_collider(:rect)
    sub_sp.set_user_ivars
    r.assert_equal(10.0, sub_sp.x, "Subclass @x does not corrupt Sprite#x")
    r.assert_equal(20.0, sub_sp.y, "Subclass @y does not corrupt Sprite#y")
    r.assert_equal(:red, sub_sp.color, "Subclass @color does not corrupt Sprite#color")
    r.assert_equal(32.0, sub_sp.width, "Subclass @width does not corrupt Sprite#width")
    r.assert_equal(Collision::TYPE_RECT, sub_sp.collider.shape_type, "Subclass @collider_shape does not corrupt Sprite#collider")
    r.assert_equal(["user_x", "user_y", :user_color, 999, :user_parent, :user_children, :user_col], sub_sp.user_snapshot, "Subclass user ivars remain intact")

    # 3d. Sprite#collider tracks move, rotate, scale, auto-size, and collider= assignment
    trk = Sprite.new(100, 100, nil, width: 40, height: 20)
    trk.set_collider(:default)
    r.assert_in_delta(40.0, trk.collider.width, 0.001, "Default collider tracks initial width")
    trk.width = 60
    r.assert_in_delta(60.0, trk.collider.width, 0.001, "Default collider tracks resized width")
    trk.x = 150
    trk.angle = 90
    trk.scale = 2.0
    r.assert_in_delta(150.0, trk.collider.center_x, 0.001, "Collider tracks x")
    r.assert_in_delta(90.0, trk.collider.angle, 0.001, "Collider tracks angle")
    r.assert_in_delta(2.0, trk.collider.scale_x, 0.001, "Collider tracks scale_x")
    assigned = Collision.circle(0, 0, 12)
    trk.collider = assigned
    r.assert_in_delta(150.0, trk.collider.center_x, 0.001, "Assigned shape syncs to Sprite pose")
    r.assert_in_delta(24.0, trk.collider.effective_radius, 0.001, "Assigned circle reflects Sprite scale")

    # 3e. Sprite#collider_at= and collider_offset_x/y= update collider center
    off_sp = Sprite.new(100, 200, nil, width: 40, height: 60)
    off_sp.set_collider(:rect, width: 20, height: 20)
    off_sp.collider_at = :bottom_center
    r.assert_equal(:bottom_center, off_sp.collider_at, "collider_at returns :bottom_center")
    r.assert_in_delta(0.5, off_sp.collider_at_x, 0.001, "collider_at_x returns 0.5")
    r.assert_in_delta(1.0, off_sp.collider_at_y, 0.001, "collider_at_y returns 1.0")
    r.assert_in_delta(230.0, off_sp.collider.center_y, 0.001, "collider_at= shifts collider center_y")
    off_sp.collider_offset_x = 12.0
    off_sp.collider_offset_y = -8.0
    r.assert_in_delta(112.0, off_sp.collider.center_x, 0.001, "collider_offset_x= shifts collider center_x")
    r.assert_in_delta(222.0, off_sp.collider.center_y, 0.001, "collider_offset_y= shifts collider center_y")
    off_sp.pivot = :top_left
    off_sp.collider_at = :pivot
    r.assert_equal(:pivot, off_sp.collider_at, "collider_at returns :pivot")
    r.assert_in_delta(0.0, off_sp.collider_at_x, 0.001, "collider_at_x follows pivot_x when :pivot")
    r.assert_in_delta(0.0, off_sp.collider_at_y, 0.001, "collider_at_y follows pivot_y when :pivot")

    # 4. Hit#part_a / part_b, Sprite#penetration, and Sprite#penetrations
    deep_part = Sprite.new(115, 100)
    deep_part.set_collider(:rect, width: 20, height: 20)

    wall_sp = Sprite.new(120, 100)
    wall_sp.set_collider(:rect, width: 20, height: 20)

    hit_sp = deep_part.penetration(wall_sp)
    r.assert(hit_sp.is_a?(Collision::Hit), "Sprite#penetration returns Hit")
    r.assert(hit_sp.part_a.equal?(deep_part), "Hit#part_a identifies self sprite")
    r.assert(hit_sp.part_b.equal?(wall_sp), "Hit#part_b identifies target sprite")
    r.assert_in_delta(15.0, hit_sp.depth, 0.01, "Sprite#penetration returns overlap depth (15.0)")

    all_hits = deep_part.penetrations(wall_sp)
    r.assert_equal(1, all_hits.length, "Sprite#penetrations returns 1 hit for standalone sprite")

    # 5. API consistency regressions: Sound looping/samples, Tilemap color default, Window.text_* removal
    wav_path = File.expand_path("../assets/sounds/sample.wav", __dir__)
    snd_loop = Sound.load(wav_path, looping: true, loop_start_sample: 10, loop_end_sample: 100)
    r.assert_equal(true, snd_loop.looping?, "Sound.load(looping: true) enables looping")
    r.assert(snd_loop.length_samples > 0, "Sound#length_samples returns positive sample count")
    r.assert_equal(10, snd_loop.loop_start_sample, "Sound.load(loop_start_sample:) sets loop start")
    r.assert_equal(100, snd_loop.loop_end_sample, "Sound.load(loop_end_sample:) sets loop end")
    snd_loop.set_loop_points_samples(20, 80)
    r.assert_equal(20, snd_loop.loop_start_sample, "Sound#set_loop_points_samples updates loop_start_sample")
    r.assert_equal(80, snd_loop.loop_end_sample, "Sound#set_loop_points_samples updates loop_end_sample")
    r.assert_equal(false, snd_loop.respond_to?(:length_pcm), "Sound#length_pcm is removed")
    r.assert_equal(false, snd_loop.respond_to?(:set_loop_points_pcm), "Sound#set_loop_points_pcm is removed")
    snd_loop.dispose

    tm_def = Tilemap.new([], tile_width: 16, tile_height: 16)
    r.assert_equal(nil, tm_def.color, "Tilemap#color defaults to nil (no tint)")
    tm_layer = tm_def.add_layer(:bg, [[0]])
    r.assert_equal(nil, tm_layer.color, "Tilemap::Layer#color defaults to nil (no tint)")

    r.assert_equal(false, Window.respond_to?(:text_width), "Window.text_width is removed")
    r.assert_equal(false, Window.respond_to?(:text_size), "Window.text_size is removed")
    r.assert_equal(false, Window.respond_to?(:text_height), "Window.text_height is removed")

    r.summary
  end
end

ok = ZenooBugTest.run_all
exit(ok ? 0 : 1)
