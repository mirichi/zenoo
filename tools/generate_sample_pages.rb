#!/usr/bin/env ruby
# frozen_string_literal: true

# Zenoo Sample Page & Index Generator
# 1. ../zenoo-pages/samples/index.html (サンプル一覧目次) の生成
# 2. ビルドされた各サンプルの index.html へのメタデータ・Rubyコード注入

require "fileutils"

BASE_DIR = File.expand_path("..", __dir__)
SAMPLES_DIR = File.join(BASE_DIR, "samples")
ORDER_FILE = File.join(SAMPLES_DIR, "order.txt")
INDEX_TEMPLATE = File.join(BASE_DIR, "tools", "templates", "sample_index.html")
DOCS_SAMPLES_DIR = (ENV["DOCS_SAMPLES_DIR"] && !ENV["DOCS_SAMPLES_DIR"].empty?) ? ENV["DOCS_SAMPLES_DIR"] : File.join(File.dirname(BASE_DIR), "zenoo-pages", "samples")

HTML_ESCAPE_MAP = {
  "&" => "&amp;",
  "<" => "&lt;",
  ">" => "&gt;",
  '"' => "&quot;",
  "'" => "&#x27;"
}.freeze

def escape_html(str)
  str.to_s.gsub(/[&<>"']/, HTML_ESCAPE_MAP)
end

def titleize_name(name)
  name.tr("_", " ").split(/(\s+)/).map { |part| part.match?(/\A\s+\z/) ? part : part.capitalize }.join
end

def parse_sample_metadata(filepath)
  filename = File.basename(filepath)
  name = File.basename(filename, File.extname(filename))

  category = "General"
  title = titleize_name(name)
  desc = ""

  content = File.read(filepath, encoding: "UTF-8").gsub("\r\n", "\n")

  lines = content.split("\n", -1)
  lines.first(15).each do |line|
    line_clean = line.strip
    if (m_cat = /\A#\s*category\s*:\s*(.+)\z/i.match(line_clean))
      category = m_cat[1].strip
    end
    if (m_title = /\A#\s*title\s*:\s*(.+)\z/i.match(line_clean))
      title = m_title[1].strip
    end
    if (m_desc = /\A#\s*(?:desc|description)\s*:\s*(.+)\z/i.match(line_clean))
      desc = m_desc[1].strip
    end
  end

  {
    name: name,
    filename: filename,
    filepath: filepath,
    category: category,
    title: title,
    desc: desc,
    code: content
  }
end

def load_sample_order
  return {} unless File.file?(ORDER_FILE)

  order = {}
  idx = 0
  File.readlines(ORDER_FILE, encoding: "UTF-8").each do |line|
    entry = line.strip
    next if entry.empty? || entry.start_with?("#")

    name = File.basename(entry, File.extname(entry))
    unless order.key?(name)
      order[name] = idx
      idx += 1
    end
  end
  order
end

def get_all_samples
  return [] unless File.directory?(SAMPLES_DIR)

  order = load_sample_order
  fallback_idx = order.size
  files = Dir.children(SAMPLES_DIR).select { |f| f.end_with?(".rb") }.sort
  files.sort_by! { |f| [order.fetch(File.basename(f, File.extname(f)), fallback_idx), f] }
  files.map { |f| parse_sample_metadata(File.join(SAMPLES_DIR, f)) }
end

def generate_index(samples)
  FileUtils.mkdir_p(DOCS_SAMPLES_DIR)
  template = File.read(INDEX_TEMPLATE, encoding: "UTF-8").gsub("\r\n", "\n")

  categories = {}
  samples.each do |s|
    cat = s[:category]
    categories[cat] ||= []
    categories[cat] << s
  end

  content_html = []
  if samples.empty?
    content_html << '<p class="empty-note">まだサンプルがありません。</p>'
  else
    categories.each do |cat, items|
      content_html << '<section class="category-section">'
      content_html << "  <h2>#{escape_html(cat)}</h2>"
      content_html << '  <ul class="sample-list">'
      items.each do |item|
        href = "#{item[:name]}/index.html"
        content_html << '    <li class="sample-item">'
        content_html << "      <a class=\"sample-link\" href=\"#{href}\">#{escape_html(item[:title])}</a>"
        unless item[:desc].empty?
          content_html << "      <span class=\"sample-desc\">#{escape_html(item[:desc])}</span>"
        end
        content_html << "    </li>"
      end
      content_html << "  </ul>"
      content_html << "</section>"
    end
  end

  index_html = template.gsub("{{CONTENT}}") { content_html.join("\n") }
  out_path = File.join(DOCS_SAMPLES_DIR, "index.html")
  File.write(out_path, index_html, mode: "wb:UTF-8")
  puts "Generated #{out_path} (#{samples.size} sample(s))"
end

def inject_metadata_to_html(target_html_path, rb_path)
  raise Errno::ENOENT, "HTML not found: #{target_html_path}" unless File.file?(target_html_path)
  raise Errno::ENOENT, "Ruby script not found: #{rb_path}" unless File.file?(rb_path)

  meta = parse_sample_metadata(rb_path)
  escaped_code = escape_html(meta[:code])

  content = File.read(target_html_path, encoding: "UTF-8").gsub("\r\n", "\n")

  content = content
    .gsub("<!--TITLE-->") { escape_html(meta[:title]) }
    .gsub("<!--CATEGORY-->") { escape_html(meta[:category]) }
    .gsub("<!--DESCRIPTION-->") { escape_html(meta[:desc]) }
    .gsub("<!--FILENAME-->") { escape_html(meta[:filename]) }
    .gsub("<!--CODE-->") { escaped_code }

  File.write(target_html_path, content, mode: "wb:UTF-8")
  puts "Injected metadata & code into #{target_html_path}"
end

def main
  if ARGV[0] == "--list"
    get_all_samples.each { |s| puts s[:name] }
    return
  end

  if ARGV.length > 2 && ARGV[0] == "--inject"
    inject_metadata_to_html(ARGV[1], ARGV[2])
    return
  end

  samples = get_all_samples
  generate_index(samples)
end

main if __FILE__ == $0
