# frozen_string_literal: true

# Zenoo 公開 API リファレンス (.agents/skills/zenoo/references/*.md) 自動生成スクリプト
#
# 使い方:
#   ruby .agents/skills/zenoo/scripts/generate_references.rb
#
# lib/zenoo/*.rb および lib/zenoo/ext/**/*.rb を Prism AST で解析し、
# private / protected / 内部命名 (__*, raw_*, @api private) を除いた公開メソッド一覧を出力します。

require "prism"
require "fileutils"

ROOT_DIR = File.expand_path("../../../..", __dir__)
SKILL_DIR = File.expand_path("..", __dir__)
REF_DIR = File.join(SKILL_DIR, "references")

# カテゴリ別出力グループ定義
GROUPS = [
  { file: "window.md",      title: "Window",              sources: ["lib/zenoo/window.rb"] },
  { file: "sprite.md",      title: "Sprite",              require_note: "Sprite はコア同梱。コマアニメーション (`add_animation` / `play` 等) は `require 'zenoo/ext/animator'`", sources: ["lib/zenoo/sprite.rb", "lib/zenoo/ext/animator.rb"] },
  { file: "input.md",       title: "Input",               sources: ["lib/zenoo/input.rb"] },
  { file: "collision.md",   title: "Collision",           require_note: "基本形状・交差判定 (`check` / `check_all`) はコア同梱。押し出し/MTV (`Hit` / `penetration` / `push_out_of`) は `require 'zenoo/ext/penetration'`、2D 空間ハッシュ (`SpatialWorkspace` / `*_spatial`) は `require 'zenoo/ext/spatial_hash'`", sources: ["lib/zenoo/collision.rb", "lib/zenoo/ext/penetration.rb", "lib/zenoo/ext/spatial_hash.rb"] },
  { file: "physics.md",     title: "Physics",             require: "zenoo/ext/physics", sources: ["lib/zenoo/ext/physics.rb"] },
  { file: "camera.md",      title: "Camera",              sources: ["lib/zenoo/camera.rb"] },
  { file: "image.md",       title: "Image / TextureAtlas", sources: ["lib/zenoo/image.rb", "lib/zenoo/native.rb"], only_namespace: "Zenoo::Image" },
  { file: "sound.md",       title: "Audio / Sound",       require_note: "Audio / Sound はコア同梱。動的波形合成 (`SoundEffect`) は `require 'zenoo/ext/sound_effect'`", sources: ["lib/zenoo/sound.rb", "lib/zenoo/ext/sound_effect.rb"] },
  { file: "synth.md",       title: "Integrated Synthesizer (YM2151 FM / PSG / PCM / MML)", require: "zenoo/ext/synth", sources: ["lib/zenoo/ext/synth.rb", "lib/zenoo/ext/synth/player.rb", "lib/zenoo/ext/synth/mml.rb", "lib/zenoo/ext/synth/fm_patch.rb", "lib/zenoo/ext/synth/psg_patch.rb", "lib/zenoo/ext/synth/pcm_patch.rb", "lib/zenoo/ext/synth/presets.rb"] },
  { file: "tween.md",       title: "Tween / Easing",      require_note: "Tween / Tweenable は `require 'zenoo/ext/tween'`、Easing 単体は `require 'zenoo/ext/easing'`", sources: ["lib/zenoo/ext/tween.rb", "lib/zenoo/ext/easing.rb"] },
  { file: "tilemap.md",     title: "Tilemap",             require: "zenoo/ext/tilemap", sources: ["lib/zenoo/ext/tilemap.rb"] },
  { file: "particle.md",    title: "Particle",            require: "zenoo/ext/particle", sources: ["lib/zenoo/ext/particle.rb"] },
  { file: "canvas.md",      title: "Canvas",              require: "zenoo/ext/canvas", sources: ["lib/zenoo/ext/canvas.rb"] },
  { file: "mesh.md",        title: "Mesh / Ribbon / InstanceBuffer / Bone / SkinnedMesh", require_note: "Mesh はコア同梱。応用形状 (`Mesh.ring` / `polygon`) は `require 'zenoo/ext/mesh_shapes'`、軌跡リボン (`Ribbon`) は `require 'zenoo/ext/ribbon'`、`InstanceBuffer` は `require 'zenoo/ext/instance_buffer'`、`Bone` は `require 'zenoo/ext/bone'`、`SkinnedMesh` は `require 'zenoo/ext/skinned_mesh'`", sources: ["lib/zenoo/mesh.rb", "lib/zenoo/ext/mesh_shapes.rb", "lib/zenoo/ext/ribbon.rb", "lib/zenoo/ext/instance_buffer.rb", "lib/zenoo/ext/bone.rb", "lib/zenoo/ext/skinned_mesh.rb"] },
  { file: "font.md",        title: "Font",                sources: ["lib/zenoo/font.rb"] },
  { file: "color.md",       title: "Color",               sources: ["lib/zenoo/color.rb"] },
  { file: "scene.md",       title: "Scene",               require: "zenoo/ext/scene", sources: ["lib/zenoo/ext/scene.rb"] },
  { file: "shader.md",      title: "Shader",              sources: ["lib/zenoo/shader.rb", "lib/zenoo/native.rb"], only_namespace: "Zenoo::Shader" },
  { file: "virtual_pad.md", title: "VirtualPad",          require: "zenoo/ext/virtual_pad", sources: ["lib/zenoo/ext/virtual_pad.rb"] },
  { file: "ui.md",          title: "UI (Retained Mode)",  require: "zenoo/ext/ui", sources: ["lib/zenoo/ext/ui.rb", "lib/zenoo/ext/ui/widget.rb", "lib/zenoo/ext/ui/containers.rb", "lib/zenoo/ext/ui/widgets.rb", "lib/zenoo/ext/ui/builder.rb", "lib/zenoo/ext/ui/theme.rb"] },
  { file: "profiler.md",    title: "Profiler / Browser",  require_note: "Browser はコア同梱。Profiler は `require 'zenoo/ext/profiler'`", sources: ["lib/zenoo/browser.rb", "lib/zenoo/ext/profiler.rb"] }
].freeze

class DocExtractor
  Entry = Struct.new(:namespace, :kind, :signature, :summary, :line, :source_rel, keyword_init: true)

  def initialize(source, source_rel)
    @source = source
    @lines = source.lines
    @source_rel = source_rel
    @result = Prism.parse(source)
    @comment_by_line = {}
    @result.comments.each do |c|
      line_no = c.location.start_line
      @comment_by_line[line_no] = c.slice
    end
    @entries = []
    @includes = Hash.new { |h, k| h[k] = [] }
  end

  attr_reader :entries, :includes

  def extract!
    walk(@result.value, [], false, :public)
    self
  end

  private

  def walk(node, ns_stack, in_sclass, default_vis)
    return unless node

    case node
    when Prism::ProgramNode
      walk(node.statements, ns_stack, in_sclass, default_vis)
    when Prism::StatementsNode
      cur_vis = default_vis
      node.body.each do |stmt|
        if visibility_call?(stmt)
          cur_vis = update_visibility(stmt, cur_vis)
        else
          walk(stmt, ns_stack, in_sclass, cur_vis)
        end
      end
    when Prism::ModuleNode
      _, api_private = extract_doc_above(node.location.start_line)
      return if api_private
      name = const_path_name(node.constant_path)
      walk(node.body, ns_stack + [name], false, :public)
    when Prism::ClassNode
      _, api_private = extract_doc_above(node.location.start_line)
      return if api_private
      name = const_path_name(node.constant_path)
      walk(node.body, ns_stack + [name], false, :public)
    when Prism::SingletonClassNode
      is_self = node.expression.is_a?(Prism::SelfNode)
      walk(node.body, ns_stack, is_self ? true : in_sclass, :public)
    when Prism::DefNode
      return if default_vis != :public && node.receiver.nil?
      name_str = node.name.to_s
      return if internal_name?(name_str)

      summary, api_private = extract_doc_above(node.location.start_line)
      return if api_private

      is_class_method = in_sclass || node.receiver.is_a?(Prism::SelfNode)
      params_str = extract_params(node)
      prefix = is_class_method ? "." : "#"
      sig = "#{prefix}#{name_str}#{params_str}"

      @entries << Entry.new(
        namespace: ns_stack.join("::"),
        kind: is_class_method ? :class_method : :instance_method,
        signature: sig,
        summary: summary,
        line: node.location.start_line,
        source_rel: @source_rel
      )
    when Prism::CallNode
      handle_call_node(node, ns_stack, in_sclass, default_vis)
    end
  end

  def handle_call_node(node, ns_stack, in_sclass, default_vis)
    return unless node.receiver.nil?

    case node.name
    when :include
      if node.arguments
        node.arguments.arguments.each do |arg|
          @includes[ns_stack.join("::")] << arg.slice
        end
      end
    when :attr_reader, :attr_writer, :attr_accessor
      return if default_vis != :public
      return unless node.arguments

      summary, api_private = extract_doc_above(node.location.start_line)
      return if api_private

      prefix = in_sclass ? "." : "#"
      names = node.arguments.arguments.filter_map do |arg|
        arg.is_a?(Prism::SymbolNode) ? arg.unescaped : nil
      end
      return if names.empty?

      names.each do |attr_name|
        next if internal_name?(attr_name)
        sigs = case node.name
               when :attr_reader   then ["#{prefix}#{attr_name}"]
               when :attr_writer   then ["#{prefix}#{attr_name}="]
               when :attr_accessor then ["#{prefix}#{attr_name}", "#{prefix}#{attr_name}="]
               end
        sigs.each do |sig|
          @entries << Entry.new(
            namespace: ns_stack.join("::"),
            kind: :attribute,
            signature: sig,
            summary: summary.empty? ? "(#{node.name})" : summary,
            line: node.location.start_line,
            source_rel: @source_rel
          )
        end
      end
    end
  end

  def visibility_call?(node)
    node.is_a?(Prism::CallNode) &&
      node.receiver.nil? &&
      [:public, :private, :protected, :module_function].include?(node.name)
  end

  def update_visibility(node, current_vis)
    # 引数なしの private / public / protected だけブロックスコープの可視性を切り替える
    return current_vis if node.arguments && !node.arguments.arguments.empty?
    case node.name
    when :public, :module_function then :public
    when :private then :private
    when :protected then :protected
    else current_vis
    end
  end

  def const_path_name(node)
    case node
    when Prism::ConstantReadNode then node.name.to_s
    when Prism::ConstantPathNode then node.slice
    else node.slice
    end
  end

  def internal_name?(name)
    name.start_with?("__") || name.start_with?("raw_")
  end

  def extract_params(def_node)
    return "" unless def_node.parameters
    if def_node.lparen_loc && def_node.rparen_loc
      start_off = def_node.lparen_loc.start_offset
      end_off = def_node.rparen_loc.end_offset
      raw = @source.byteslice(start_off...end_off)
      raw.gsub(/\s+/, " ").strip
    else
      "(#{def_node.parameters.slice.gsub(/\s+/, ' ').strip})"
    end
  end

  def divider_comment?(cleaned)
    cleaned.match?(/\A[=\-*_~]{3,}\z/)
  end

  def extract_doc_above(start_line)
    # メソッド定義直前の連続コメントブロックを遡る（区切り線バナーで止める）
    lines = []
    ln = start_line - 1
    in_banner = false
    while ln >= 1
      c = @comment_by_line[ln]
      line_text = @lines[ln - 1]
      break unless c && line_text && line_text.lstrip.start_with?("#")

      cleaned = c.sub(/\A#+\s?/, "").strip
      if divider_comment?(cleaned)
        # メソッド自身のコメントを集めたあとで区切り線に当たったらバナーより上は無視
        break unless lines.empty?
        in_banner = !in_banner
        ln -= 1
        next
      end
      break if in_banner

      lines.unshift(c)
      ln -= 1
    end

    api_private = lines.any? { |l| l.include?("@api private") }
    summary = ""
    lines.each do |raw|
      cleaned = raw.sub(/\A#+\s?/, "").strip
      next if cleaned.empty?
      next if divider_comment?(cleaned)
      next if cleaned.start_with?("frozen_string_literal:")
      next if cleaned.start_with?("-")
      summary = cleaned
      break
    end

    # 直上コメントと同一行の末尾コメント (# ...) の両方で @api private を検知する
    inline = @comment_by_line[start_line]
    if inline
      api_private ||= inline.include?("@api private")
      if summary.empty?
        cleaned = inline.sub(/\A#+\s?/, "").strip
        summary = cleaned unless cleaned.empty? || divider_comment?(cleaned) || cleaned == "@api private"
      end
    end

    [summary, api_private]
  end
end

def escape_md_cell(str)
  str.gsub("|", "\\|")
end

FileUtils.mkdir_p(REF_DIR)
index_rows = []

GROUPS.each do |group|
  all_entries = []
  all_includes = Hash.new { |h, k| h[k] = [] }

  group[:sources].each do |rel|
    abs = File.join(ROOT_DIR, rel)
    unless File.exist?(abs)
      warn "[WARN] Missing source file: #{rel}"
      next
    end
    ext = DocExtractor.new(File.read(abs, encoding: "UTF-8"), rel).extract!
    entries = group[:only_namespace] ? ext.entries.select { |e| e.namespace == group[:only_namespace] } : ext.entries
    all_entries.concat(entries)
    ext.includes.each do |ns, mods|
      next if group[:only_namespace] && ns != group[:only_namespace]

      all_includes[ns].concat(mods)
    end
  end

  by_ns = all_entries.group_by(&:namespace)
  out = []
  out << "<!-- AUTO-GENERATED by .agents/skills/zenoo/scripts/generate_references.rb. Do not edit manually. -->"
  out << "# #{group[:title]} API Reference"
  out << ""
  if group[:require]
    out << "Require: `require '#{group[:require]}'`"
  elsif group[:require_note]
    out << "Require: #{group[:require_note]}"
  else
    out << "Require: `require 'zenoo'` (コア同梱)"
  end
  out << "Source of Truth: #{group[:sources].map { |s| "`#{s}`" }.join(', ')}"
  out << ""

  by_ns.each do |ns, list|
    out << "## `#{ns}`"
    incs = all_includes[ns].uniq
    out << "" << "- include: #{incs.map { |m| "`#{m}`" }.join(', ')}" unless incs.empty?
    out << ""
    out << "| メソッド | 概要 | 定義 |"
    out << "| :--- | :--- | :--- |"
    list.each do |e|
      sig_cell = "`#{escape_md_cell(e.signature)}`"
      sum_cell = escape_md_cell(e.summary)
      loc_cell = "`#{e.source_rel}:L#{e.line}`"
      out << "| #{sig_cell} | #{sum_cell} | #{loc_cell} |"
    end
    out << ""
  end

  out_path = File.join(REF_DIR, group[:file])
  File.write(out_path, out.join("\n"), mode: "wb:UTF-8")

  namespaces = by_ns.keys.reject(&:empty?).join(", ")
  req_col = if group[:require]
              "`require '#{group[:require]}'`"
            elsif group[:require_note]
              escape_md_cell(group[:require_note])
            else
              "コア (`require 'zenoo'`)"
            end
  index_rows << "| [#{group[:title]}](#{group[:file]}) | #{req_col} | #{escape_md_cell(namespaces)} | #{all_entries.size} |"
end

index_out = []
index_out << "<!-- AUTO-GENERATED by .agents/skills/zenoo/scripts/generate_references.rb. Do not edit manually. -->"
index_out << "# Zenoo 公開 API リファレンス一覧"
index_out << ""
index_out << "再生成コマンド: `ruby .agents/skills/zenoo/scripts/generate_references.rb`"
index_out << ""
index_out << "| モジュール / カテゴリ | Require | 名前空間 | 抽出シンボル数 |"
index_out << "| :--- | :--- | :--- | ---: |"
index_out.concat(index_rows)
index_out << ""

File.write(File.join(REF_DIR, "INDEX.md"), index_out.join("\n"), mode: "wb:UTF-8")
puts "Generated #{GROUPS.size} reference files + INDEX.md in #{REF_DIR}"
