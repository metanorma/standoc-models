#!/usr/bin/env ruby
# Structural validation of the document-style profile instances in
# document-style/. Mirrors the enumerations of the LML models in
# standoc/models/standard_document/document_style/. Full LutaML instance
# validation is the follow-up once lutaml-model bindings exist for the schema.
#
#   ruby scripts/validate_document_styles.rb            # the committed profiles
#   ruby scripts/validate_document_styles.rb --selftest # the validator itself
require "yaml"

ENUMS = {
  "target" => %w[clause annex figure subfigure table formula example note
                 note_to_entry term_entry footnote figure_footnote
                 table_footnote],
  "scope" => %w[frontmatter body annex],
  "format" => %w[arabic loweralpha upperalpha lowerroman upperroman],
  "restart" => %w[document frontmatter annex clause term_entry figure table],
  "marker" => %w[dash middot bullet loweralpha_paren arabic_paren
                 lowerroman_paren none],
  "element" => %w[example note note_to_entry figure subfigure table formula
                  annex annex_obligation key footnote figure_footnote
                  table_footnote column part],
  "xref_target" => %w[chapter clause annex figure subfigure table formula example
                      note note_to_entry term_entry list_item column page],
  "position" => %w[above below inside_top_right inside_bottom page_bottom_right
                   page_bottom_left running_head_right running_head_left],
  "placement_element" => %w[table_title figure_title subfigure_title unit_statement
                            note_in_figure note_in_table footnote_in_figure
                            footnote_in_table terminator_line page_number_odd
                            page_number_even running_head_odd running_head_even],
  "provenance" => %w[prescribed current_flavour authored_default],
}.freeze

PROFILES_DIR = File.join(__dir__, "..", "document-style")

def enum_problems(name, where, value, enum_key)
  return [] if ENUMS.fetch(enum_key).include?(value)
  ["#{name}: #{where}: #{value.inspect} not in #{enum_key} (#{ENUMS.fetch(enum_key).join(', ')})"]
end

def provenance_problems(name, where, rule)
  rule.key?("provenance") ? enum_problems(name, where, rule["provenance"], "provenance") : []
end

def numbering_problems(name, rule, index)
  where = "numbering[#{index}]"
  problems = %w[target scope format restart].flat_map do |key|
    enum_problems(name, where, rule[key], key)
  end
  problems.concat(provenance_problems(name, where, rule))
  problems << "#{name}: #{where}: pattern missing" unless rule["pattern"]
  problems
end

def list_problems(name, lists)
  levels = lists.is_a?(Hash) ? (lists["level"] || []) : []
  levels.each_with_index.flat_map do |level, index|
    where = "lists.level[#{index}]"
    enum_problems(name, where, level["marker"], "marker") +
      provenance_problems(name, where, level)
  end
end

def label_problems(name, rule, index)
  where = "labels[#{index}]"
  problems = enum_problems(name, where, rule["element"], "element")
  problems.concat(provenance_problems(name, where, rule))
  problems << "#{name}: #{where}: template missing" unless rule["template"]
  problems
end

def placement_problems(name, rule, index)
  where = "placement[#{index}]"
  enum_problems(name, where, rule["element"], "placement_element") +
    enum_problems(name, where, rule["position"], "position")
end

# Returns one problem string per defect; empty when the profile is valid.
def profile_problems(name, doc)
  return ["#{name}: not a mapping"] unless doc.is_a?(Hash)

  problems = %w[identifier title provenance numbering lists]
    .reject { |key| doc.key?(key) }
    .map { |key| "#{name}: missing required key #{key}" }
  problems.concat(enum_problems(name, "provenance", doc["provenance"], "provenance"))
  (doc["numbering"] || []).each_with_index do |rule, index|
    problems.concat(numbering_problems(name, rule, index))
  end
  problems.concat(list_problems(name, doc["lists"]))
  (doc["labels"] || []).each_with_index do |rule, index|
    problems.concat(label_problems(name, rule, index))
  end
  (doc["xrefs"] || []).each_with_index do |rule, index|
    problems.concat(enum_problems(name, "xrefs[#{index}]", rule["target"], "xref_target"))
  end
  (doc["placement"] || []).each_with_index do |rule, index|
    problems.concat(placement_problems(name, rule, index))
  end
  problems
end

def run_profiles
  paths = Dir[File.join(PROFILES_DIR, "*.yml")].sort
  problems = paths.flat_map do |path|
    profile_problems(File.basename(path), YAML.safe_load(File.read(path)))
  end
  abort problems.join("\n") unless problems.empty?
  warn "document-style profiles OK (#{paths.size} files)"
end

def valid_profile
  {
    "identifier" => "selftest", "title" => "Selftest", "provenance" => "prescribed",
    "numbering" => [{ "target" => "clause", "scope" => "body", "pattern" => "%1.%2",
                      "format" => "arabic", "restart" => "clause" }],
    "lists" => { "max_depth" => 2, "level" => [{ "depth" => 1, "marker" => "dash",
                                                 "separator" => "x", "terminator" => "y" }] },
    "labels" => [{ "element" => "note", "template" => "N%1" }],
    "xrefs" => [{ "target" => "clause", "template" => "%1" }],
    "placement" => [{ "element" => "figure_title", "position" => "below" }],
  }
end

def run_selftest
  bad = valid_profile
  bad["provenance"] = "bogus"
  bad["numbering"].first["target"] = "nope"
  bad["numbering"].first.delete("pattern")
  bad["lists"]["level"].first["marker"] = "asterisk"
  bad.delete("title")
  bad["labels"] = [{ "element" => "sidecar", "template" => "x" }, { "element" => "note" }]
  bad["xrefs"] = [{ "target" => "chapter" }, { "target" => "appendix", "template" => "x" }]
  bad["placement"] = [{ "element" => "table_title", "position" => "middle" }]
  problems = profile_problems("selftest-bad", bad)
  abort "selftest: the validator accepted a bad profile" if problems.empty?
  expected = %w[provenance numbering[0] numbering[0] lists.level[0] labels[0] labels[1] xrefs[1] placement[0]]
  missing = expected.reject { |where| problems.any? { |p| p.include?(where) } }
  abort "selftest: not reported: #{missing.join(', ')}" unless missing.empty?
  abort "selftest: the missing key was not reported" unless problems.any? { |p| p.include?("missing required key title") }

  problems = profile_problems("selftest-good", valid_profile)
  abort "selftest: the validator rejected a valid profile: #{problems.join('; ')}" unless problems.empty?
  warn "document-style validator selftest OK (#{expected.size + 1} defects found in the bad profile)"
end

if ARGV == ["--selftest"]
  run_selftest
elsif ARGV.empty?
  run_profiles
else
  abort "Usage: ruby scripts/validate_document_styles.rb [--selftest]"
end
