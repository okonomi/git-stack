#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../lib/git_stack"

GitStack::Cli.new(ARGV).run
