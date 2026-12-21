# Metanorma standoc document models — unified build.
#
# One Makefile for the whole monorepo. Per-flavour phony targets exist for
# CI parallelism: `make bipm`, or `make all` for everything.

# Single source of truth for the flavour list — also read by deploy.yml
# and the metanorma/ci path-filter job.
FLAVORS := $(shell cat flavors.txt)

# <flavour>/models/*.lml (top level only) are the rendered diagram views;
# <flavour>/models/<package>/*.lml subdirectories are definition modules
# included by the views. The wildcard is deliberately non-recursive.

.PHONY: all clean verify $(FLAVORS)

all: $(FLAVORS)

# generate every flavour's diagrams; the ELK layout renders SVG in-process,
# no graphviz (lutaml-diagram#3). The render goes through scripts/render_lml.rb
# because two gems ship a `lutaml-lml` executable — lutaml-diagram's takes
# `generate`, lutaml >= 0.12.5's answers "expected export, verify or import" —
# and which one the bin name resolves to is not ours to control.
define FLAVOR_RULES
$(1): $(1)-images
.PHONY: $(1)-images
$(1)-images: $$(patsubst $(1)/models/%.lml,$(1)/images/%.svg,$$(wildcard $(1)/models/*.lml))
$(1)/images/%.svg: $(1)/models/%.lml
	@mkdir -p $(1)/images
	bundle exec ruby scripts/render_lml.rb $$< --layout elk -o $$@ -t svg
endef
$(foreach f,$(FLAVORS),$(eval $(call FLAVOR_RULES,$(f))))

# Structural content-type check (the ci#302/#303 gate, restated for SVG):
# every committed diagram must parse as SVG — root element svg, positive
# size, at least one node — so dot source or truncated output fails the
# build loudly. Ruby + stdlib REXML behaves identically on every CI OS,
# so the file(1)-based Windows skip is retired with the PNG renderer.
verify:
	ruby -rrexml/document -e 'bad=0;count=0;Dir.glob(ARGV).sort.each{|p|begin;root=REXML::Document.new(File.read(p)).root;w=root.attributes["width"].to_f;h=root.attributes["height"].to_f;ok=root.name=="svg"&&w>0&&h>0&&!root.get_elements("//rect").empty?;rescue StandardError;ok=false;end;unless ok;warn "ERROR: #{p} is not a valid SVG";bad+=1;end;count+=1};exit 1 if bad>0;warn "verify: #{count} SVG file(s) OK"' $(FLAVORS:%=%/images/*.svg)
	ruby scripts/validate_document_styles.rb --selftest
	ruby scripts/validate_document_styles.rb

clean:
	rm -f $(FLAVORS:%=%/images/*.svg)
