require "jing"
require "tmpdir"

def validate_sample(schema, sample)
  errors = Jing.new(schema, encoding: "UTF-8").validate(sample)
  return if errors.empty?

  errors.each do |error|
    warn "#{error[:source]}:#{error[:line]}:#{error[:column]}: #{error[:message]}"
  end
  abort "#{schema} failed to validate #{sample}"
end

def namespaced_sample(name)
  File.read("samples/#{name}.xml").sub(
    "<metanorma ", '<metanorma xmlns="https://www.metanorma.org/ns/standoc" '
  )
end

semantic = "standoc-compile.rng"
%w[standoc-compile.rng ogc.rng isostandard-compile.rng].each do |schema|
  validate_sample(schema, "samples/bibliographic-lists.xml")
end

%w[floating-title embedded standoc-semantic iso-semantic iec-semantic
   cie-semantic oiml-semantic wmo-semantic ietf-semantic jis-semantic
   nist-semantic nist-empty-preface un-semantic].each do |name|
  validate_sample(semantic, "samples/#{name}.xml")
end

# A relative packaging destination belongs to the caller's working directory.
Dir.mktmpdir("standoc-validation-", "..") do |dir|
  system("sh", "grammars/copy.sh", File.basename(dir), chdir: "..", exception: true)
  abort "Missing vendored #{semantic}" unless File.file?(File.join(dir, semantic))
end

# Validate from an isolated directory so a missing sibling cannot be
# resolved accidentally from the build tree.
Dir.mktmpdir do |dir|
  system("sh", "copy.sh", dir, exception: true)
  schema = File.join(dir, semantic)
  sample = File.join(dir, "sample.xml")
  document = namespaced_sample("embedded")
  File.write(sample, document)
  validate_sample(schema, sample)

  standoc = namespaced_sample("standoc-semantic")
  invalid = {
    "invalid untitled flag" => standoc.sub('untitled="true"', 'untitled="maybe"'),
    "ordered marker on an unordered list" => standoc.sub("nobullet", "roman"),
    "missing paragraph ID in a body list" => standoc.sub(' id="item"', ""),
    "update unit without a unit name" => standoc.sub(' unit="B-400"', ""),
    "zero amendment sequence" => standoc.sub('sequence="1"', 'sequence="0"'),
    "invalid update date" => standoc.sub("2026-08-01", "2026-02-30"),
    "invalid image size" => namespaced_sample("cie-semantic").sub("324pt", "324pts"),
    "text inside a bookmark" => namespaced_sample("iso-semantic").sub(
      'anchor="source"/>', 'anchor="source">text</bookmark>'
    ),
    "missing sections" => document.sub(/<sections>.*<\/sections>/m, ""),
    "standalone presentation" => document.sub('type="semantic"', 'type="presentation"'),
    "unknown rendering channel" => document.gsub("fmt-title", "fmt-unknown"),
    "list label without item content" => document.sub(/<p id="instruction">.*?<\/p>/, ""),
    "citation in an item label" => document.sub(
      'source="item">1', 'source="item"><origin bibitemid="ref" citeas="ISO 1"/>'
    ),
    "rendered citation without a target" => document.sub(
      'source="A"><origin bibitemid="ref"', 'source="A"><origin'
    ),
    "invalid annex flag" => document.sub("</metanorma>", '<annex commentary="maybe"/></metanorma>')
  }
  invalid.each do |description, xml|
    File.write(sample, xml)
    errors = Jing.new(schema, encoding: "UTF-8").validate(sample)
    abort "Accepted #{description}" if errors.empty?
  end
end

def check_interleaving_in_include(filename)
  errors = []
  return errors unless File.exist?(filename)
  
  lines = File.readlines(filename)
  in_include_block = false
  brace_depth = 0
  include_start_depth = 0
  
  lines.each_with_index do |line, idx|
    line_num = idx + 1
    
    # Check if we're starting an include block
    if line =~ /include\s+"[^"]+"\s*\{/
      in_include_block = true
      include_start_depth = brace_depth
      # Count braces on this line
      brace_depth += line.count('{') - line.count('}')
    elsif in_include_block
      # Update brace depth
      brace_depth += line.count('{') - line.count('}')
      
      # Check if we've exited the include block
      if brace_depth <= include_start_depth
        in_include_block = false
      end
    else
      # Not in include block, just track braces
      brace_depth += line.count('{') - line.count('}')
    end
    
    # Check for interleaving operators inside include block
    if in_include_block && line =~ /[&|]=/ && brace_depth > include_start_depth
      errors << "#{filename}:#{line_num}: Interleaving operator found inside include block: #{line.strip}"
    end
  end
  
  errors
end

ret = ""
GRAMMARS =
  %w(biblio-compile standoc-compile standoc-presentation-compile
     isostandard-compile isostandard-amd
     iec generic cc csa gbstandard m3aawg rsd ieee un ogc nist itu ietf
     iho bipm bsi jis plateau
     relaton-ieee-compile relaton-iso-compile relaton-iec-compile
     relaton-bsi-compile relaton-gb-compile relaton-mpfa-compile
     relaton-bipm-compile relaton-w3c-compile relaton-3gpp-compile
     relaton-csa-compile relaton-cc-compile relaton-ietf-compile
     relaton-iho-compile relaton-itu-compile relaton-m3aawg-compile
     relaton-nist-compile relaton-ribose-compile relaton-ogc-compile
     relaton-un-compile relaton-cen-compile relaton-ecma-compile
     relaton-cie-compile relaton-iana-compile relaton-omg-compile
     relaton-oasis-compile relaton-jis-compile relaton-etsi-compile
     relaton-plateau-compile relaton-ccdsd-compile)
    .freeze

GRAMMARS.each do |g|
  warn "validating #{g}"
  
  # Check for interleaving in include blocks
  interleave_errors = check_interleaving_in_include("#{g}.rnc")
  interleave_errors.each do |err|
    ret += "#{err}\n"
  end
  
  errors = Jing.new("#{g}.rng", encoding: "UTF-8").validate("test.xml")
  errors.each do |e|
    ret += "#{g}: #{e}" if /multiple definitions/.match?(e[:message])
  end
rescue Jing::Error => e
  ret + "#{g}: Jing failed with error: #{e}"
end
ret.empty? or warn "\n\n***ERRORS***\n#{ret}\n"
