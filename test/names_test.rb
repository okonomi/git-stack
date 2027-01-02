# frozen_string_literal: true

# Every class is in the file Zeitwerk would look for it in, and every function is in
# one of those classes. Zeitwerk itself is no help here, since Spinel resolves each
# `require_relative` while compiling.

require_relative "support/helper"

# "lib/git_stack/git/rebase_check.rb" -> "GitStack::Git::RebaseCheck"
def class_named_by(path)
  parts = path.delete_prefix("lib/").delete_suffix(".rb").split("/")
  parts.map { |part| part.split("_").map(&:capitalize).join }.join("::")
end

section "a file with a class has one, named after the path"
found = `cd '#{$root}' && find lib -name '*.rb' | LC_ALL=C sort | xargs grep -HE '^ *(class|module) [A-Z]'`.split("\n")
paths = found.map { |line| line.split(":").first }.uniq
nested = 0
paths.each do |path|
  names = found.select { |line| line.start_with?("#{path}:") }.map { |line| line.split(":").last.strip.split[1] }
  # Constants only, as in version.rb.
  next if names.length == 1

  nested += 1 if names.length > 2
  puts "#{path}: has #{names.join("::")}, not #{class_named_by(path)}" if names.join("::") != class_named_by(path)
end
puts "nested classes found: #{nested > 0 ? "yes" : "no"}"

section "every function is in a class"
# By indentation: a method, or the `class << self` around it, is indented twice, and
# three times in a directory, whose files nest their class once more.
print `cd '#{$root}' && grep -rnE '^(  )?(def |class <<)' lib bin`
print `cd '#{$root}' && grep -rnE '^    (def |class <<)' lib/git_stack/*/`

section "git/ knows nothing of stacks"
print `cd '#{$root}' && grep -rnE '(Stack::|Github|Commands::|Cli)' lib/git_stack/git.rb lib/git_stack/git | grep -vE '^[^:]*:[0-9]+: *#'`

# `Git.sh` and `Git.says` are for messages and for gh, and run nothing. The last
# pattern is for a backtick or a `system`, and leaves out plain strings.
section "git is run only in git/"
print `cd '#{$root}' && grep -rnE '(Git\\.(out(_or_empty)?|fed|records!|ok[?]|error|run|command)\\(|[.]git_options|(= *[^\" ]|system\\(.)([A-Z_]+=[^ ]* )*git )' lib bin | grep -vE '^lib/git_stack/git(/[a-z_]+)?[.]rb:'`

section "an error is raised as GitStack::Error, and only Cli prints it"
print `cd '#{$root}' && grep -rn 'Output[.]error' lib bin | grep -v '^lib/git_stack/cli[.]rb:'`

# One spelled out would be missing from GIT_STACK_DEBUG.
section "a git command to run is spelled only by Git.command"
print `cd '#{$root}' && grep -rnE '((^|=) *[^\" a-z#]|system\\(.)([A-Z_]+=[^ ]* )*git ' lib bin`

section "a full ref is put together only in git/"
print `cd '#{$root}' && grep -rnE 'refs/(heads|remotes)' lib bin | grep -vE '^lib/git_stack/git(/[a-z_]+)?[.]rb:'`

section "what git and gh print is taken apart only in git/ and Github"
print `cd '#{$root}' && grep -rnE 'Rows\\.(field|head|tail)\\(' lib | grep -vE '^lib/git_stack/(git(/[a-z_]+)?|github)[.]rb:'`

section "git config is written only through Stack::Settings, which drops what it had read"
print `cd '#{$root}' && grep -rnE 'Git::Config\.' lib | grep -v '^lib/git_stack/stack/settings.rb:'`
