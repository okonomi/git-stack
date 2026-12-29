# frozen_string_literal: true
#
# Branches whose work is already in the trunk: `sync` drops them from the stack
# instead of replaying them, and `drop` keeps their children's bases.
# See test/support/helper.rb for how the harness works and how to regenerate the snapshot.

require_relative "support/helper"

# main -> feat-a -> feat-b -> feat-c, each rewriting f.txt so that replaying a
# merged one conflicts.
def stack
  new_repo
  commit("f.txt", "f0")
  gsq("create feat-a"); commit("f.txt", "a1"); commit("f.txt", "a2")
  gsq("create feat-b"); commit("f.txt", "b1"); commit("f.txt", "b2")
  gsq("create feat-c"); commit("c.txt", "c1")
end

# Land a branch on main the way each GitHub button does. main moves first, so
# nothing is a fast-forward.
def land(how, branch)
  setup("git checkout -q main")
  commit("#{how}-#{branch}.txt", "other")
  setup("git cherry-pick main..#{branch}") if how == "rebase"
  setup("git merge -q --no-ff --no-edit #{branch}") if how == "merge"
  setup("git merge -q --squash #{branch}") if how == "squash"
  setup("git commit -qm squash-#{branch}") if how == "squash"
end

def parents
  show("parents", "for b in feat-a feat-b feat-c; do echo \"$b:$(git config --get branch.$b.stackParent)\"; done | tr '\\n' ' '")
end

def commits(branch)
  show("#{branch} above main", "git log --format=%s main..#{branch} | tr '\\n' ' '")
end

section "sync drops a branch landed by a rebase merge"
stack
land("rebase", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync drops a branch landed by a squash merge"
stack
land("squash", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync drops a branch landed by a merge commit"
stack
land("merge", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

# The parent's local branch was moved up to main; the child still holds the old copies.
section "a merged child is not replayed onto a parent already moved to main"
stack
land("rebase", "feat-b")
commit("f.txt", "later")
setup("git branch -f feat-a main")
setup("git checkout -q feat-b")
run("sync")
parents
commits("feat-c")

section "a whole stack landed at once is dropped, wherever sync is run from"
stack
land("rebase", "feat-c")
run("sync")
parents
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# feat-b's squash rewrote what feat-a's left, so nothing about feat-a alone shows it.
section "branches squashed one after the other are all dropped"
stack
land("squash", "feat-a")
setup("git checkout -q feat-b -- f.txt")
setup("git commit -qm squash-feat-b")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "a squash the trunk has since changed is missed; skipping its commits recovers"
stack
land("squash", "feat-a")
commit("f.txt", "later")
setup("git checkout -q feat-c && git rebase -q --onto feat-a feat-b feat-c")
setup("git config branch.feat-c.stackParent feat-a")
setup("git config branch.feat-c.stackBase $(git rev-parse feat-a)")
setup("git branch -qD feat-b")
run("sync")
setup("git rebase --skip") while system("test -d #{$repo}/.git/rebase-merge")
setup("git checkout -q feat-c")
run("sync")
commits("feat-c")

section "a middle branch landed alone gives its children to its parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git cherry-pick feat-b")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync --prune deletes what it dropped, moving off the current branch"
stack
land("squash", "feat-b")
setup("git checkout -q feat-b")
run("sync --prune")
show("HEAD", "git branch --show-current")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

section "sync --prune keeps a branch another worktree holds"
stack
land("squash", "feat-a")
setup("git worktree add -q #{$repo}-wt feat-a")
setup("git checkout -q feat-c")
run("sync --prune")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# Its base still names the old main, so main's commits look like its own.
section "a standby branch moved up to main by hand is not taken for merged"
new_repo
gsq("create x-main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
commit("m.txt", "m1"); commit("m.txt", "m2")
setup("git branch -f x-main main")
commit("m.txt", "m3")
setup("git checkout -q feat-a")
run("sync")
show("x-main parent", "git config --get branch.x-main.stackParent")

section "a branch with no commits yet is not taken for merged with its parent"
new_repo
commit("f.txt", "f0")
gsq("create feat-a"); commit("f.txt", "a1")
gsq("create feat-b")
gsq("create feat-c")
land("squash", "feat-a")
setup("git checkout -q feat-b")
run("sync")
parents
commits("feat-b")

section "neither is one holding only an empty commit"
new_repo
gsq("create feat-a")
setup("git commit -q --allow-empty -m start")
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git checkout -q feat-a")
run("sync")
parents

section "a partly landed branch is replayed as before"
stack
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git cherry-pick feat-a~1")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "a finished branch with nothing of its own and a gone upstream is pointed out"
new_repo
setup("git init -q --bare -b main #{$repo}-origin.git")
setup("git remote add origin #{$repo}-origin.git")
gsq("create feat-a"); setup("git push -q -u origin feat-a")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git push -q origin --delete feat-a")
run("sync")
parents

section "restack leaves a merged branch in the stack"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
land("squash", "feat-a")
setup("git checkout -q feat-a")
run("restack")
parents

# Re-anchored at the merge-base, feat-b would replay a1 and a2 and conflict.
section "drop of a merged branch keeps its children's bases"
stack
land("squash", "feat-a")
setup("git checkout -q feat-b")
run("drop feat-a")
parents
commits("feat-b")

section "drop of an unmerged branch still folds its commits into the child"
stack
setup("git checkout -q feat-b")
run("drop feat-a")
parents
commits("feat-b")
