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
                  annex annex_obligation key warning footnote figure_footnote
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
  "decimal_sign" => %w[comma point],
  "punctuation_provenance" => %w[prescribed current_flavour authored_default document],
}.freeze

# The punctuation bindings name rhoella profiles, variants and forms. When
# the rhoella gem is in the bundle, every committed binding is cross-checked
# against the shipped profiles; without it the structural checks still run,
# and the skip is stated, never silent.
begin
  require "rhoella"
  RHOELLA = Rhoella::Punctuation
  warn "rhoella present: punctuation bindings are cross-checked against the shipped profiles"
rescue LoadError
  warn "rhoella not bundled: punctuation names are not cross-checked against the shipped profiles"
end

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
  problems = lists.is_a?(Hash) && lists["restart"] ? enum_problems(name, "lists", lists["restart"], "restart") : []
  levels = lists.is_a?(Hash) ? (lists["level"] || []) : []
  levels.each_with_index.flat_map do |level, index|
    where = "lists.level[#{index}]"
    problems + enum_problems(name, where, level["marker"], "marker") +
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

def form_map_problems(name, where, map)
  return [] if map.nil?
  return ["#{name}: #{where}: not a mapping"] unless map.is_a?(Hash)

  map.flat_map do |construct, form|
    unless construct.is_a?(String) && !construct.empty?
      next ["#{name}: #{where}: construct name #{construct.inspect} is not a non-empty string"]
    end
    unless form.is_a?(String) && !form.empty?
      next ["#{name}: #{where}.#{construct}: form #{form.inspect} is not a non-empty string"]
    end
    []
  end
end

# The binding names must exist in the profile the names point at: the code
# is one rhoella ships, the variant is one the profile carries, and every
# chosen form is one the construct's own forms: map admits. An unknown name
# is a validation error, never a silent pick.
def rhoella_problems(name, binding)
  return [] unless defined?(RHOELLA)

  code = binding["profile"]
  unless RHOELLA.locales.include?(code)
    return ["#{name}: punctuation.profile: #{code.inspect} is not a profile rhoella ships (#{RHOELLA.locales.join(', ')})"]
  end

  begin
    data = RHOELLA.profile(code, variant: binding["variant"])
  rescue Rhoella::Error => e
    return ["#{name}: punctuation: #{e.message}"]
  end

  %w[forms overrides].flat_map do |slot|
    (binding[slot] || {}).filter_map do |construct, form|
      next nil unless form.is_a?(String) && !form.empty?

      unless RHOELLA::CONSTRUCTS.include?(construct)
        next "#{name}: punctuation.#{slot}: #{construct.inspect} is not a construct of the rhoella grammar (#{RHOELLA::CONSTRUCTS.join(', ')})"
      end
      admitted = (data["constructs"][construct] || {})["forms"] || {}
      if admitted.empty?
        "#{name}: punctuation.#{slot}: #{code}/#{construct} admits no named forms"
      elsif !admitted.key?(form)
        "#{name}: punctuation.#{slot}: #{form.inspect} is not a form #{code}/#{construct} admits (#{admitted.keys.join(', ')})"
      end
    end
  end
end

def punctuation_problems(name, binding)
  where = "punctuation"
  return ["#{name}: #{where}: not a mapping"] unless binding.is_a?(Hash)

  problems = []
  problems << "#{name}: #{where}: profile missing" unless binding["profile"].is_a?(String) && !binding["profile"].empty?
  if binding.key?("variant") && !(binding["variant"].is_a?(String) && !binding["variant"].empty?)
    problems << "#{name}: #{where}: variant #{binding["variant"].inspect} is not a non-empty string"
  end
  problems.concat(enum_problems(name, "#{where}.provenance", binding["provenance"], "punctuation_provenance"))
  problems.concat(form_map_problems(name, "#{where}.forms", binding["forms"]))
  problems.concat(form_map_problems(name, "#{where}.overrides", binding["overrides"]))
  problems.concat(rhoella_problems(name, binding))
  problems
end

def numbers_problems(name, numbers)
  where = "numbers"
  return ["#{name}: #{where}: not a mapping"] unless numbers.is_a?(Hash)

  problems = enum_problems(name, "#{where}.provenance", numbers["provenance"], "provenance")
  choice = numbers["decimal_sign"]
  unless choice.is_a?(Hash)
    return problems + ["#{name}: #{where}.decimal_sign: must be a named-forms mapping"]
  end

  forms = choice["forms"]
  form_names = forms.is_a?(Hash) ? forms.keys : []
  if form_names.empty?
    problems << "#{name}: #{where}.decimal_sign.forms: must name at least one admitted sign"
  else
    form_names.each do |sign|
      problems.concat(enum_problems(name, "#{where}.decimal_sign.forms", sign, "decimal_sign"))
    end
    problems.concat(enum_problems(name, "#{where}.decimal_sign.default", choice["default"], "decimal_sign"))
    if !choice["default"].nil? && !form_names.include?(choice["default"])
      problems << "#{name}: #{where}.decimal_sign.default: #{choice['default'].inspect} names no admitted form"
    end
  end
  problems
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
  # Rules for the same object and scope must differ by alternative name:
  # that name is the only thing the document instance selects by.
  (doc["numbering"] || []).map { |rule| [rule["target"], rule["scope"], rule["alternative"]] }
    .tally.select { |_, count| count > 1 }.each_key do |key|
    where = key.compact.join("/")
    problems << "#{name}: numbering: duplicate rule for #{where}"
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
  problems.concat(punctuation_problems(name, doc["punctuation"])) if doc.key?("punctuation")
  problems.concat(numbers_problems(name, doc["numbers"])) if doc.key?("numbers")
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
    "punctuation" => { "profile" => "eng-Latn", "provenance" => "prescribed" },
    "numbers" => { "decimal_sign" => { "default" => "comma",
                                         "forms" => { "comma" => {}, "point" => {} } },
                   "provenance" => "prescribed" },
  }
end

def run_selftest
  bad = valid_profile
  bad["provenance"] = "bogus"
  bad["numbering"].first["target"] = "nope"
  bad["numbering"].first.delete("pattern")
  bad["numbering"] << bad["numbering"].first.dup
  bad["lists"]["level"].first["marker"] = "asterisk"
  bad.delete("title")
  bad["labels"] = [{ "element" => "sidecar", "template" => "x" }, { "element" => "note" }]
  bad["xrefs"] = [{ "target" => "chapter" }, { "target" => "appendix", "template" => "x" }]
  bad["placement"] = [{ "element" => "table_title", "position" => "middle" }]
  bad["punctuation"] = { "variant" => "jis", "provenance" => "bogus" }
  bad["numbers"] = { "decimal_sign" => { "default" => "slash", "forms" => { "dot" => {} } },
                     "provenance" => "prescribed" }
  problems = profile_problems("selftest-bad", bad)
  abort "selftest: the validator accepted a bad profile" if problems.empty?
  expected = %w[provenance numbering[0] numbering[0] lists.level[0] labels[0] labels[1]
                xrefs[1] placement[0] punctuation punctuation.provenance numbers.decimal_sign
                duplicate\ rule]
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
