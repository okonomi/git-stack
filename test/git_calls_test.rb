# frozen_string_literal: true

# How often git is run. Each call is a process, and nearly all the time a command
# takes, but nothing it prints would show that it makes more of them.

require_relative "support/helper"

$log = "#{$tmp}/calls"
$bin = "#{$tmp}/bin"
git = `which git`.strip
system("mkdir '#{$bin}' && printf '#!/bin/sh\\necho x >> \"%s\"\\nexec \"%s\" \"$@\"\\n' '#{$log}' '#{git}' > '#{$bin}/git' && chmod +x '#{$bin}/git'")

def calls(args)
  setup("rm -f '#{$log}'; PATH='#{$bin}':\"$PATH\" #{$gs} #{args}")
  `cat '#{$log}' 2>/dev/null | wc -l`.to_i
end

def stack_of_three(name)
  setup("git checkout -q main")
  3.times do |i|
    gsq("create #{name}#{i}")
    commit("#{name}#{i}.txt", "#{name}#{i}")
  end
end

# The counts are left out: they change for good reasons, and say so only when they
# depend on the number of branches.
section "an up-to-date stack costs as many git calls however many branches it has"
new_repo
stack_of_three("a")
gsq("restack")
commands = ["tree", "restack", "sync --all", "parent"]
few = commands.map { |command| calls(command) }
3.times do |i|
  gsq("create a#{i + 3}")
  commit("a#{i + 3}.txt", "a#{i + 3}")
end
stack_of_three("b")
setup("git checkout -q a5")
# Uncommitted changes make `restack` look at every branch before it moves one.
setup("echo more >> file.txt")
many = commands.map { |command| calls(command) }
commands.each_with_index do |command, i|
  puts "#{command}: #{few[i] == many[i] && few[i] > 0 ? "the same" : "#{few[i]} for 3 branches, #{many[i]} for more"}"
end
