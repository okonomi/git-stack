# frozen_string_literal: true
#
# Every class is in the file Zeitwerk would look for it in: one class a file, named
# after it. Zeitwerk itself is no help here, since Spinel resolves each
# `require_relative` while compiling. And every function is in one of those classes.
# See test/support/helper.rb for how the harness works and how to regenerate the snapshot.

require_relative "support/helper"

# "lib/git_stack/trunk_refs.rb" -> "TrunkRefs"
def class_named_by(path)
  path.split("/").last.delete_suffix(".rb").split("_").map { |word| word.capitalize }.join
end

section "a file with a class has one, named after the file"
found = `cd '#{$root}' && grep -rE '^ *class ' lib | LC_ALL=C sort`.split("\n")
puts "classes found: #{found.empty? ? "no" : "yes"}"
last = ""
found.each do |line|
  path = line.split(":").first
  name = line.split("class ").last.split(" ").first
  puts "#{path}: has #{name}, not #{class_named_by(path)}" if name != class_named_by(path)
  puts "#{path}: has a second class, #{name}" if path == last
  last = path
end

section "the commands directory holds what is in Commands, and nothing else does"
print `cd '#{$root}' && grep -rL '^  module Commands$' lib/git_stack/commands`
print `cd '#{$root}' && grep -rl '^  module Commands$' lib | grep -v '^lib/git_stack/commands/'`

section "every function is in a class"
# By indentation: a method is indented twice, and three times in a command, whose
# class is in Commands.
print `cd '#{$root}' && grep -rnE '^(  )?def ' lib bin`
print `cd '#{$root}' && grep -rn '^    def ' lib/git_stack/commands`
