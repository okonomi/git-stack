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

# A call that is not printed would be missing just when someone looks for it, so what is
# printed is checked against what git saw.
section "GIT_STACK_DEBUG prints every git command, on stderr alone"
new_repo
origin = new_dir
setup("git init -q --bare -b main '#{origin}' && git remote add origin '#{origin}' && git push -q -u origin main")
stack_of_three("c")
setup("git checkout -q c0")
commit("more.txt", "more")
["tree", "restack", "submit", "create d", "track c1", "down", "drop d --delete", "sync --prune"].each do |args|
  setup("rm -f '#{$log}'; GIT_STACK_DEBUG= PATH='#{$bin}':\"$PATH\" #{$gs} #{args} 2>'#{$tmp}/err' | tee '#{$tmp}/out'")
  seen = `cat '#{$log}' 2>/dev/null | wc -l`.to_i
  printed = `grep -c '^debug: git ' '#{$tmp}/err'`.to_i
  stray = `grep -c 'debug:' '#{$tmp}/out'`.to_i
  puts "#{args}: #{seen == printed && seen > 0 ? "all" : "#{printed} of #{seen}"} printed#{", and #{stray} on stdout" if stray > 0}"
end
run("parent")

# Up to the first write only: after one, asking again can be right.
section "nothing is asked of git twice before the first write"
def repeats(args)
  setup("(GIT_STACK_DEBUG= #{$gs} #{args} 2>'#{$tmp}/err')")
  # Left out from the first write on.
  setup("(sed -E \"/^debug: git (config ('|--add|--unset)|push|rebase)/,\\$d\" '#{$tmp}/err' | grep '^debug: ' > '#{$tmp}/asked')")
  asked = `cat '#{$tmp}/asked' | wc -l`.to_i
  again = `sort '#{$tmp}/asked' | uniq -d`.strip
  again = "none" if again.empty?
  # An empty log would have no repeats either.
  again = "only #{asked} calls seen" if asked < 5
  puts "#{args}: #{again}"
end
new_repo
origin = new_dir
setup("git init -q --bare -b main '#{origin}' && git remote add origin '#{origin}' && git push -q -u origin main")
stack_of_three("e")
repeats("submit")
setup("(git checkout -q main && git merge -q --squash e1 && git commit -q -m squash && git checkout -q e2)")
repeats("sync")
setup("git branch wt-a main && git branch wt-b main")
gsq("anchor wt-a wt-b")
repeats("tree")
# On an anchor, and down to it: both depend on which branches are trunks and anchors.
repeats("create g wt-a")
repeats("down")

section "looking for merged branches asks as much of git however many branches there are"
def asked_before_replaying
  setup("(GIT_STACK_DEBUG= #{$gs} sync 2>'#{$tmp}/err')")
  `sed '/^debug: git rebase/,$d' '#{$tmp}/err' | grep -cE '^debug: git (for-each-ref|rev-parse|rev-list|merge-tree|merge-base|diff|cherry)'`.to_i
end
new_repo
stack_of_three("f")
setup("git checkout -q main"); commit("m1.txt", "m1"); setup("git checkout -q f2")
few = asked_before_replaying
3.times do |i|
  gsq("create f#{i + 3}")
  commit("f#{i + 3}.txt", "f#{i + 3}")
end
setup("git checkout -q main"); commit("m2.txt", "m2"); setup("git checkout -q f5")
many = asked_before_replaying
puts(few == many && few > 0 ? "the same" : "#{few} for 3 branches, #{many} for 6")
