#!/usr/bin/env ruby
# Baseline structural validation of document-style profile instances in
# document-style/. Mirrors the enumerations of the LML models in
# standoc/models/standard_document/document_style/. Full LutaML instance
# validation is the follow-up once lutaml-model bindings exist for the schema.
require "yaml"

ENUMS = {
  "target" => %w[clause annex figure subfigure table formula example note
                 term_entry footnote figure_footnote table_footnote],
  "scope" => %w[frontmatter body annex],
  "format" => %w[arabic loweralpha upperalpha lowerroman upperroman],
  "restart" => %w[document frontmatter annex clause term_entry figure table],
  "marker" => %w[dash middot bullet loweralpha_paren arabic_paren none],
  "element" => %w[example note figure subfigure table formula annex
                  annex_obligation key footnote figure_footnote table_footnote
                  column part],
  "xref_target" => %w[chapter clause annex figure subfigure table formula example
                      note term_entry list_item column page],
  "position" => %w[above below inside_top_right inside_bottom page_bottom_right
                   page_bottom_left running_head_right running_head_left],
  "placement_element" => %w[table_title figure_title subfigure_title unit_statement
                            note_in_figure note_in_table footnote_in_figure
                            footnote_in_table terminator_line page_number_odd
                            page_number_even running_head_odd running_head_even],
  "provenance" => %w[prescribed current_flavour authored_default],
}.freeze

def check_enum(file, where, value, enum_key)
  allowed = ENUMS.fetch(enum_key)
  return if allowed.include?(value)
  abort "#{file}: #{where}: #{value.inspect} not in #{enum_key} (#{allowed.join(', ')})"
end

errors = 0
Dir[File.join(__dir__, "..", "document-style", "*.yml")].sort.each do |path|
  file = File.basename(path)
  doc = YAML.safe_load(File.read(path))
  %w[identifier title provenance numbering lists].each do |key|
    next if doc[key]
    warn "#{file}: missing required key #{key}"
    errors += 1
  end
  check_enum(file, "provenance", doc["provenance"], "provenance") if doc["provenance"]
  (doc["numbering"] || []).each_with_index do |rule, i|
    w = "numbering[#{i}]"
    check_enum(file, w, rule["target"], "target")
    check_enum(file, w, rule["scope"], "scope")
    check_enum(file, w, rule["format"], "format")
    check_enum(file, w, rule["restart"], "restart")
    check_enum(file, "#{w}.provenance", rule["provenance"], "provenance") if rule["provenance"]
    abort "#{file}: #{w}: pattern missing" unless rule["pattern"]
  end
  lists = doc["lists"] || {}
  (lists["level"] || []).each_with_index do |level, i|
    w = "lists.level[#{i}]"
    check_enum(file, w, level["marker"], "marker")
    check_enum(file, "#{w}.provenance", level["provenance"], "provenance") if level["provenance"]
  end
  (doc["labels"] || []).each_with_index do |rule, i|
    w = "labels[#{i}]"
    check_enum(file, w, rule["element"], "element")
    check_enum(file, "#{w}.provenance", rule["provenance"], "provenance") if rule["provenance"]
    abort "#{file}: #{w}: template missing" unless rule["template"]
  end
  (doc["xrefs"] || []).each_with_index do |rule, i|
    w = "xrefs[#{i}]"
    check_enum(file, w, rule["target"], "xref_target")
  end
  (doc["placement"] || []).each_with_index do |rule, i|
    w = "placement[#{i}]"
    check_enum(file, w, rule["element"], "placement_element")
    check_enum(file, w, rule["position"], "position")
  end
end

if errors.positive?
  abort "#{errors} profile error(s)"
end
puts "document-style profiles OK (#{Dir[File.join(__dir__, '..', 'document-style', '*.yml')].size} files)"
