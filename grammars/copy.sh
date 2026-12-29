#!/bin/sh
set -eu
grammar_dir=$(dirname "$0")
destination=${1:-"$grammar_dir/../../metanorma-standoc/lib/metanorma/validate"}
destination=$(CDPATH= cd "$destination" && pwd)
cd "$grammar_dir"

version=$(git tag --sort=committerdate | tail -1)

# Keep Trang's relative includes and external MathML references together.
cp basicdoc.rng reqt.rng biblio.rng biblio-standoc.rng \
  metanorma-mathml.rng mathml4*.rng "$destination/"
sed "/<grammar /a\\
<!-- VERSION $version -->
" standoc.rng > "$destination/standoc.rng"

# The namespace on the entry point is inherited by its included grammars.
sed 's|<grammar |<grammar ns="https://www.metanorma.org/ns/standoc" |' \
  standoc-compile.rng > "$destination/standoc-compile.rng"
