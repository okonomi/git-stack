#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../lib/git_stack"

# Each argument is converted because Spinel's optparse widens `ARGV` to untyped, and
# with it every type an argument reaches. A `dup` or `to_s` stays untyped.
GitStack::Cli.new(ARGV.map { String(it) }).run
