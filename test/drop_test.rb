# frozen_string_literal: true

# drop: splicing a branch out and reconnecting its children.

require_relative "support/helper"

section "drop reconnects children to the trunk the dropped branch rested on"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
# plain git, so `drop` has to read feat-a's trunk out of history
setup("git checkout -q -b feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q develop")
run("drop feat-a")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind develop", "git rev-list --count feat-b..develop")

section "drop splices the bottom branch out, reparenting children onto trunk"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
# from trunk, so HEAD is not one of the branches moved
setup("git checkout -q main")
run("drop feat-a")
show("feat-a stackParent (untracked)", "git config --get branch.feat-a.stackParent")
show("feat-a still exists", "git show-ref --verify --quiet refs/heads/feat-a && echo yes || echo no")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind main", "git rev-list --count feat-b..main")
show("feat-c stackParent", "git config --get branch.feat-c.stackParent")
show("HEAD", "git branch --show-current")

section "drop a middle branch reconnects children to the grandparent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
run("drop feat-b")
show("feat-c stackParent", "git config --get branch.feat-c.stackParent")
show("feat-b stackParent (untracked)", "git config --get branch.feat-b.stackParent")
show("HEAD", "git branch --show-current")

section "drop reparents every child of a branch with multiple children"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main")
run("drop feat-a")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-c stackParent", "git config --get branch.feat-c.stackParent")

section "drop --delete removes the branch ref after splicing"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
run("drop feat-a --delete")
show("feat-a exists", "git show-ref --verify --quiet refs/heads/feat-a && echo yes || echo no")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("HEAD", "git branch --show-current")

section "drop falls back to trunk when the dropped branch's own parent is gone"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
# feat-b's parent is now a dead name: non-empty, but no branch to reconnect to
setup("git checkout -q main")
setup("git branch -D feat-a")
run("drop feat-b")
show("feat-c stackParent", "git config --get branch.feat-c.stackParent")
show("feat-c stackBase == main tip",
     'test "$(git config --get branch.feat-c.stackBase)" = "$(git rev-parse main)" && echo yes || echo no')

section "drop --delete on the current branch survives a dead recorded parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git branch -D feat-a")
setup("git checkout -q feat-b")
run("drop feat-b --delete")
show("feat-b exists", "git show-ref --verify --quiet refs/heads/feat-b && echo yes || echo no")
show("HEAD", "git branch --show-current")

section "drop speaks of children only when there are some"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -D feat-a")
run("drop")

section "drop says so when the branch is in no stack, and can still delete it"
new_repo
setup("git branch loose")
run("drop loose")
run("drop loose --delete")

section "drop refuses a trunk and a non-existent branch"
new_repo
gsq("create feat-a")
run("drop main")
run("drop nope")

section "drop with no argument splices the current branch"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
run("drop")
show("feat-a stackParent (untracked)", "git config --get branch.feat-a.stackParent")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("HEAD", "git branch --show-current")

# main has moved, so the splice replays feat-b, which leaves HEAD there.
section "dropping an unmerged branch passes its commits on, and returns to where it ran"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main"); commit("m.txt", "m1")
run("drop feat-a")
show("feat-b above main", "git log --format=%s main..feat-b | tr '\\n' ' '")
show("HEAD", "git branch --show-current")

# Without a restack in between, feat-c still has feat-a's old commit.
section "drop after the branch below was amended does not replay its old commits"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a && echo a2 > a.txt && git commit -qa --amend -m a2")
setup("git checkout -q feat-c")
run("drop feat-b")
show("feat-c commits", "git log --reverse --format=%s feat-a..feat-c | tr '\\n' ' '")
show("a.txt", "cat a.txt")

section "drop with no argument needs a branch checked out"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q --detach")
run("drop")

# git's reason names the worktree in words that differ between versions, so only
# the outcome and our own line show.
section "drop --delete fails when git keeps the branch, which is spliced all the same"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main && git worktree add -q #{wt} feat-a")
show("exit", "out=$(#{$gs} drop feat-a --delete 2>&1); echo $?; echo \"$out\" | grep ^error:")
show("feat-a stackParent (untracked)", "git config --get branch.feat-a.stackParent")

# With the branch on a remote, `git checkout feat-a` would create it again.
section "drop --delete of the current branch does not bring it back from its remote"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git init -q --bare #{origin} && git remote add origin #{origin} && git push -q origin feat-a")
run("drop --delete")
show("feat-a exists", "git show-ref --verify --quiet refs/heads/feat-a && echo yes || echo no")
show("HEAD", "git branch --show-current")

section "drop keeps the commits of a deleted parent that were not merged"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git cherry-pick feat-b")
setup("git checkout -q feat-c && git branch -D feat-a")
run("drop feat-b --delete")
show("feat-c", "git log --reverse --format=%s main..feat-c | tr '\\n' ' '")
