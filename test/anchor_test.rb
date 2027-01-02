# frozen_string_literal: true

# anchors: registering the branch a worktree tool made for a worktree, and
# stacks created on top of it.
#
# An anchor here is a plain branch at main; the worktree it would normally be
# checked out in does not change what these commands record.

require_relative "support/helper"

section "anchor with no arguments lists the anchors"
new_repo
run("anchor")
setup("git branch wt-x")
gsq("anchor wt-x")
run("anchor")

section "anchor registers branches alongside the existing ones"
new_repo
setup("git branch wt-x")
setup("git branch wt-y")
run("anchor wt-x")
run("anchor wt-y")
show("stack.anchor", "git config --get-all stack.anchor | tr '\\n' ' '")

section "anchor refuses a missing branch, a trunk, a repeat and a stacked branch"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
run("anchor nope")
run("anchor main")
run("anchor wt-x")
run("anchor feat-a")
setup("git branch wt-y")
run("anchor wt-y wt-y")

section "unanchor removes an anchor and keeps the branch"
new_repo
setup("git branch wt-x")
setup("git branch wt-y")
gsq("anchor wt-x wt-y")
run("unanchor wt-x")
run("unanchor wt-y")
run("unanchor wt-y")
show("wt-x still a branch", "git rev-parse --verify --quiet refs/heads/wt-x >/dev/null && echo yes || echo no")

section "create on an anchor stacks on the trunk and records the anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
run("create feat-a")
show("feat-a parent", "git config --get branch.feat-a.stackParent")
show("feat-a base == wt-x", 'test "$(git config --get branch.feat-a.stackBase)" = "$(git rev-parse wt-x)" && echo yes || echo no')
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor")
show("wt-x used", "git config --get branch.wt-x.stackAnchorUsed")
show("wt-x parent (none)", "git config --get branch.wt-x.stackParent || echo none")

section "create on a stacked branch inherits its anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
run("create feat-b")
show("feat-b parent", "git config --get branch.feat-b.stackParent")
show("feat-b anchor", "git config --get branch.feat-b.stackAnchor")

section "create elsewhere records no anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
run("create feat-a")
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor || echo none")

section "an anchor is never a parent"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q -b feat-a")
run("track wt-x")
gsq("track main")
run("parent wt-x")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

section "unanchor clears the anchor from its stacks"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a")
run("unanchor wt-x")
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor || echo none")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

section "a branch that leaves its stack leaves its anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c")
run("drop feat-a")
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor || echo none")
show("feat-b anchor", "git config --get branch.feat-b.stackAnchor")
run("untrack")
show("feat-c anchor", "git config --get branch.feat-c.stackAnchor || echo none")

section "tree draws an anchor as a heading over its stacks"
new_repo
setup("git branch wt-x")
setup("git branch wt-y")
gsq("anchor wt-x wt-y")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q wt-x")
gsq("create fix-c"); commit("c.txt", "c1")
setup("git checkout -q main")
gsq("create other"); commit("o.txt", "o1")
setup("git checkout -q feat-b")
run("tree")

section "tree says when an anchor has fallen behind its trunk"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main"); commit("m.txt", "m2")
run("tree")

section "tree marks an anchor done once every branch on it is deleted"
new_repo
setup("git branch wt-x")
setup("git branch wt-y")
gsq("anchor wt-x wt-y")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
setup("git merge -q --no-ff -m merge-a feat-a")
setup("git branch -D feat-a")
run("tree")

section "down from a stack's root goes to its anchor, not the trunk"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b")
run("down")
show("HEAD", "git branch --show-current")
run("down")
show("HEAD", "git branch --show-current")
run("down")
show("HEAD", "git branch --show-current")

section "up from an anchor goes to its only stack"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a")
setup("git checkout -q wt-x")
run("up")
show("HEAD", "git branch --show-current")

section "up from an anchor with several stacks lists them"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q main")
gsq("create other")
setup("git checkout -q wt-x")
gsq("create feat-a")
setup("git checkout -q wt-x")
gsq("create fix-c")
setup("git checkout -q wt-x")
run("up")
run("up fix-c")
show("HEAD", "git branch --show-current")
setup("git checkout -q wt-x")
run("up other")

section "up from an anchor with no stack says so"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
run("up")

section "a deleted anchor is unregistered, and its stacks released, by the next command"
new_repo
setup("git branch wt-x")
setup("git branch wt-y")
gsq("anchor wt-x wt-y")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
setup("git branch -D wt-x")
run("tree")
show("stack.anchor", "git config --get-all stack.anchor | tr '\\n' ' '")
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor || echo none")
show("feat-a parent", "git config --get branch.feat-a.stackParent")
run("tree")

# wt-y comes second, so that its place in the list shows.
section "a renamed anchor keeps its stacks and its place"
new_repo
setup("git branch wt-x && git branch wt-y")
gsq("anchor wt-x wt-y")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -m wt-x wt-m && git branch -m wt-m wt-z")
run("tree")
show("stack.anchor", "git config --get-all stack.anchor | tr '\\n' ' '")
show("feat-b anchor", "git config --get branch.feat-b.stackAnchor")
run("tree")

# wt-old was called wt-x before the anchor was made.
section "a deleted anchor is not taken for a branch that had its name before"
new_repo
setup("git branch wt-x && git branch -m wt-x wt-old && git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git branch -D wt-x")
run("tree")

section "a finished anchor removed by the worktree tool is unregistered by the next command"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
setup("git merge -q --no-ff -m merge-a feat-a")
setup("git branch -D feat-a wt-x")
run("anchor")

# x-main -> feat-a -> feat-b and x-main -> fix-c, x-main being tracked: a
# worktree's standby branch used as a parent rather than as an anchor.
def stacks_on_standby
  new_repo
  gsq("create x-main")
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q x-main")
  gsq("create fix-c"); commit("c.txt", "c1")
  setup("git checkout -q x-main")
end

def recorded
  %w[x-main feat-a feat-b fix-c].each do |name|
    show(name, "echo \"parent=$(git config --get branch.#{name}.stackParent) " \
               "anchor=$(git config --get branch.#{name}.stackAnchor)\"")
  end
end

section "anchor adopts the stacks already grown on a standby branch"
stacks_on_standby
setup("git config branch.x-main.stackSync local")
bases = "git config --get-regexp 'branch.(feat-a|feat-b|fix-c).stackBase'"
before = `cd #{$repo} && #{bases}`
run("anchor x-main")
recorded
puts "bases kept: #{`cd #{$repo} && #{bases}` == before ? "yes" : "no"}"
show("modes", "git config --get-regexp stacksync")
show("x-main used", "git config --get branch.x-main.stackAnchorUsed")
run("tree")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q x-main")
run("sync")
run("tree")
show("feat-b above main", "git log --format=%s main..feat-b | tr '\\n' ' '")

section "a standby branch moved up by hand, its children left behind, is adopted"
stacks_on_standby
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git branch -f x-main main && git checkout -q x-main")
run("anchor x-main")
run("sync")
show("fix-c above main", "git log --format=%s main..fix-c | tr '\\n' ' '")

# The local trunk lags; stack.trunkUpstream is off, which must not matter.
section "a standby branch at the remote's trunk is not ahead of it"
stacks_on_standby
add_origin
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git push -q -u origin main")
setup("git reset -q --hard HEAD~1")
setup("git checkout -q x-main && git merge -q --ff-only origin/main")
run("anchor x-main")
recorded

section "a branch with commits of its own is not adopted, and nothing changes"
stacks_on_standby
commit("x.txt", "x1")
setup("git branch y-main main")
run("anchor y-main x-main")
recorded
show("anchors", "git config --get-all stack.anchor || echo none")

section "neither is one stacked on another branch"
stacks_on_standby
setup("git checkout -q feat-b")
gsq("create feat-d")
run("anchor feat-d")

section "a tracked branch with nothing on it just becomes an anchor"
new_repo
gsq("create x-main")
run("anchor x-main")
show("x-main config", "git config --get-regexp '^branch.x-main' || echo none")

section "an untracked branch that is still a parent is adopted too"
stacks_on_standby
gsq("untrack")
run("anchor x-main")
recorded

section "stacks grown on an untracked branch go to the trunk it rests on"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
setup("git checkout -q -b wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git config --unset branch.wt-x.stackParent")
run("anchor wt-x")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

section "an adopted stack with a mode of its own keeps it"
new_repo
gsq("create wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git config branch.wt-x.stackSync github && git config branch.feat-a.stackSync local")
run("anchor wt-x")
show("feat-a mode", "git config --get branch.feat-a.stackSync")

section "an adopted stack without a mode takes it on every branch"
new_repo
gsq("create wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git config branch.wt-x.stackSync github")
run("anchor wt-x")
show("modes", "git config --get-regexp stacksync")

section "unanchor with no arguments lists the anchors"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
run("unanchor")

section "track and parent refuse to give the anchor itself a parent"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
run("track")
run("track main")
run("parent main")
run("parent")
show("wt-x parent", "git config --get branch.wt-x.stackParent")
gsq("unanchor wt-x")
run("track")

section "unanchor leaves the stacks of another anchor on it"
new_repo
setup("git branch wt-x && git branch wt-y")
gsq("anchor wt-x wt-y")
setup("git checkout -q wt-x")
gsq("create feat-x")
setup("git checkout -q wt-y")
gsq("create feat-y")
gsq("unanchor wt-x")
show("feat-y anchor", "git config --get branch.feat-y.stackAnchor")

section "up from an anchor lists its stacks by name, without one whose branch is gone"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-c")
setup("git checkout -q wt-x")
gsq("create feat-a")
setup("git checkout -q wt-x")
gsq("create feat-b")
setup("git checkout -q wt-x && git update-ref -d refs/heads/feat-b")
run("up")

# git reads a key with no "=" as true, and lists it with nothing after the name.
section "a hand-written stackAnchor without a value is no anchor"
new_repo
gsq("create feat-a")
setup("printf '[branch \"feat-a\"]\\n\\tstackAnchor\\n' | tee -a .git/config")
run("tree")

section "an anchor cannot be a trunk as well, nor be dropped"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
run("plant wt-x")
run("init main wt-x")
run("drop wt-x --delete")
show("trunks", "git config --get-all stack.trunk")
show("wt-x", "git rev-parse --verify --quiet refs/heads/wt-x >/dev/null && echo kept")

def membership(*names)
  names.each { |name| show("#{name} anchor", "git config --get branch.#{name}.stackAnchor || echo none") }
end

# Each has a branch on it, which has to come along.
section "a branch that joins a stack takes its anchor, and one that leaves it does not keep it"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
gsq("create feat-a wt-x"); commit("a.txt", "a1")
gsq("create other main"); commit("o.txt", "o1")
gsq("create other-top"); commit("p.txt", "p1")
setup("git checkout -q other")
run("parent feat-a")
membership("other", "other-top")
gsq("create third main"); commit("t.txt", "t1")
setup("git checkout -q other")
run("track third")
membership("other", "other-top")

section "a branch moved onto the trunk stays with its anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
gsq("create feat-a wt-x"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
run("parent main")
membership("feat-b")
