#!/usr/bin/env ruby
# frozen_string_literal: true

require "lutaml/diagram"

Lutaml::Cli::LmlCommands.start(["generate", *ARGV])
