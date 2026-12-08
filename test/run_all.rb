# frozen_string_literal: true

require "rbconfig"

ruby_bin = RbConfig.ruby
root = File.expand_path("..", __dir__)

core_script = File.join(root, "test", "test_core_bugs.rb")
gfx_script  = File.join(root, "test", "test_gfx_bugs.rb")
init_script = File.join(root, "test", "test_window_init.rb")

puts "=== 1/3: Core Logic Tests (Headless) ==="
core_ok = system(ruby_bin, core_script)

puts ""
puts "=== 2/3: Graphics & Runtime Tests (ZENOO_TEST_FRAMES=3) ==="
gfx_ok = system({ "ZENOO_TEST_FRAMES" => "3" }, ruby_bin, gfx_script)

puts ""
puts "=== 3/3: Window Pre-loop Initialization Tests ==="
init_ok = system(ruby_bin, init_script)

puts ""
if core_ok && gfx_ok && init_ok
  puts "ALL TESTS PASSED."
  exit(0)
else
  warn "SOME TESTS FAILED (core=#{core_ok}, gfx=#{gfx_ok}, init=#{init_ok})."
  exit(1)
end
