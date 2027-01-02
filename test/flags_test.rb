# frozen_string_literal: true

# version, the global flags, and the arity/flag checks every command shares.

require_relative "support/helper"

section "version shows the program version"
new_repo
run("version")

# No `new_repo` here or in the next section: both run in the repo built above, so
# reordering sections changes the repo they use.
section "global flags are parsed with optparse"
run("-v")
run("--version")
run("-h")
show("no command prints the same help", "test \"$(#{$gs})\" = \"$(#{$gs} help)\" && echo yes || echo no")

section "an unknown flag is rejected"
run("--bogus")

section "an unknown command is rejected"
run("bogus")

# The last two shows prove nothing was created or moved.
section "commands reject extra arguments and flags they do not take"
new_repo
gsq("create feat-a")
# one per rule, not one per command
run("create feat-b main unexpected")
run("tree bogus")
run("ls bogus")
run("parent main unexpected")
run("restack --delete")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")
show("HEAD", "git branch --show-current")

# `git stack down "$maybe_unset"` is the ordinary way to get an empty argument.
section "an empty argument is not counted as a positional"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
run("tree ''")
run("drop '' feat-a")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
