# frozen_string_literal: true

require 'webrick'

# ==============================================================================
# Zenoo ローカル開発サーバー (tools/server.rb)
# 使い方:
#   ruby tools/server.rb                 # ポート 8088 で ../zenoo-pages (examples/ & samples/) を配信
#   ruby tools/server.rb examples        # ポート 8088 で ../zenoo-pages/examples を配信
#   ruby tools/server.rb samples         # ポート 8088 で ../zenoo-pages/samples を配信
#   ruby tools/server.rb wasm            # ポート 8089 で build/wasm を配信
#   ruby tools/server.rb <dir> [port]    # 指定ディレクトリを配信
#   ruby tools/server.rb 8080            # 任意ポートで ../zenoo-pages を配信
# ==============================================================================

ZENOO_ROOT = File.expand_path('..', __dir__)

pages_root = ENV.fetch('ZENOO_PAGES_DIR', File.expand_path('../zenoo-pages', ZENOO_ROOT))
target_arg = ARGV.find { |a| !a.match?(/^\d+$/) }

port = if ARGV.any? { |a| a =~ /^\d+$/ }
         ARGV.find { |a| a =~ /^\d+$/ }.to_i
       else
         target_arg&.downcase == 'wasm' ? 8089 : 8088
       end

root = if target_arg && Dir.exist?(target_arg)
         File.expand_path(target_arg)
       else
         case target_arg&.downcase
         when 'wasm'     then File.expand_path('build/wasm', ZENOO_ROOT)
         when 'examples' then File.expand_path('examples', pages_root)
         when 'samples'  then File.expand_path('samples', pages_root)
         else                 File.expand_path(pages_root)
         end
       end

mime_types = WEBrick::HTTPUtils::DefaultMimeTypes.merge(
  'wasm' => 'application/wasm',
  'data' => 'application/octet-stream'
)

server = WEBrick::HTTPServer.new(
  Port: port,
  DocumentRoot: root,
  BindAddress: '0.0.0.0',
  MimeTypes: mime_types
)

server.mount_proc('/__debug_log') do |req, res|
  msg = req.query['msg'] || req.body
  line = "[Browser Log] #{msg}\n"
  $stdout.print(line)
  $stdout.flush
  File.open(File.expand_path('build/browser_debug.log', ZENOO_ROOT), 'a') { |f| f.write(line) }
  res.status = 200
  res['Access-Control-Allow-Origin'] = '*'
  res.body = 'OK'
end

trap('INT') { server.shutdown }

puts "=========================================================="
puts " Zenoo Web Showcase Server"
puts " Root Directory : #{root}"
puts " Local Access   : http://localhost:#{port}/"
puts " Network Access : http://0.0.0.0:#{port}/"
puts "=========================================================="

server.start
