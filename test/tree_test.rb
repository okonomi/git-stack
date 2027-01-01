# frozen_string_literal: true

# tree that renders the stack: untracked subtrees, detached stacks, a hand-edited parent cycle.
# See test/support/helper.rb for how the harness works and how to regenerate the snapshot.

require_relative "support/helper"

section "tree renders the whole stack"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
run("tree")

# The untracked parent exists but is recorded nowhere: the trunk walk never reaches it
# and it is not missing, so its subtree could vanish from `tree` while `restack` still
# follows it (#58).
section "tree keeps the subtree of a branch that was untracked"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
gsq("untrack")
run("tree")
show("feat-a stackParent (untracked)", "git config --get branch.feat-a.stackParent")
show("feat-b stackParent (still recorded)", "git config --get branch.feat-b.stackParent")
# tracking feat-a again puts the stack back under the trunk, note and all
gsq("track")
run("tree")

# The child sorts before its root, so scanning for roots rather than climbing to
# them would draw it twice.
section "a detached stack is drawn once, from its top, whatever its branches are named"
new_repo
gsq("create feat-mid"); commit("m.txt", "m1")
gsq("create zzz-top"); commit("z.txt", "z1")
gsq("create aaa-leaf"); commit("l.txt", "l1")
setup("git checkout -q feat-mid")
gsq("untrack")
run("tree")

# `parent`/`track` refuse a cycle, but hand-edited config can hold one, and it
# is reachable from no trunk.
section "tree renders a hand-edited parent cycle instead of dropping it"
new_repo
setup("git branch feat-a main")
setup("git branch feat-b main")
setup("git config branch.feat-a.stackParent feat-b")
setup("git config branch.feat-b.stackParent feat-a")
run("tree")

section "tree draws an anchor, and its stacks, under the trunk it rests on"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
setup("git checkout -q -b wt-x")
gsq("anchor wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
run("tree")

section "tree measures an anchor against the trunk's upstream"
new_repo
setup("git init -q --bare #{$repo}-origin.git && git remote add origin #{$repo}-origin.git && git push -q -u origin main")
setup("git config stack.trunkUpstream true")
setup("git branch wt-x")
gsq("anchor wt-x")
commit("m.txt", "m1")
setup("git push -q origin main && git reset -q --hard HEAD~1")
run("tree")

section "tree draws a stack recording an unregistered anchor as an ordinary one"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git config branch.feat-a.stackAnchor wt-x")
run("tree")

# A git that fails on the batched atom, as one older than 2.41 does.
section "tree counts commits with a git that lacks ahead-behind"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
setup("git init -q --bare #{$repo}-origin.git && git remote add origin #{$repo}-origin.git")
setup("git checkout -q main && git push -q -u origin main"); commit("m.txt", "m1")
setup("git push -q origin main && git reset -q --hard HEAD~1")
$path = ENV.fetch("PATH", nil)
$git = gval("command -v git")
setup("mkdir #{$repo}-bin && printf '#!/bin/sh\\ncase \"$*\" in *ahead-behind*) exit 129;; esac\\nexec \"%s\" \"$@\"\\n' '#{$git}' > #{$repo}-bin/git && chmod +x #{$repo}-bin/git")
ENV["PATH"] = "#{$repo}-bin:#{$path}"
show("the atom fails", "git for-each-ref --format='%(ahead-behind:HEAD)' >/dev/null 2>&1; echo $?")
run("tree")
setup("git config stack.trunkUpstream true")
run("tree")
ENV["PATH"] = $path

# `feat-a~1` is a commit to git, so counting against it would succeed.
section "tree does not count against a parent that is not a branch"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git config branch.feat-b.stackParent feat-a~1")
run("tree")
