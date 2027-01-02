# frozen_string_literal: true

# up / down / parent: walking the stack, including untracked parents and detached
# roots.

require_relative "support/helper"

section "down and parent walk an untracked branch to the trunk it rests on"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git checkout -q -b feat-d"); commit("x.txt", "x1")
run("parent")
run("down")
show("HEAD", "git branch --show-current")
setup("git checkout -q main")
setup("git checkout -q -b feat-m"); commit("m.txt", "m1")
run("parent")
run("down")
show("HEAD", "git branch --show-current")

section "down / up navigate the stack"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
run("down")
show("HEAD", "git branch --show-current")
run("down")
show("HEAD", "git branch --show-current")
setup("git checkout -q feat-a")
run("up")
show("HEAD", "git branch --show-current")

section "up with multiple children requires a choice"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b")
setup("git checkout -q feat-a")
gsq("create feat-c")
setup("git checkout -q feat-a")
run("up")
run("up feat-c")
show("HEAD", "git branch --show-current")

# One section on purpose: a disagreement between the four only shows side by side
# (#85). `down` lands on feat-a, which `tree` does not draw, because `restack` replays
# feat-b onto it.
section "up and down round-trip through an untracked parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
gsq("untrack")
setup("git checkout -q main")
run("tree")
run("up")
show("HEAD", "git branch --show-current")
run("parent")
run("down")
show("HEAD", "git branch --show-current")
run("down")
show("HEAD", "git branch --show-current")

section "parent and down name the untracked parent they walk to"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
gsq("untrack")
setup("git checkout -q feat-b")
run("tree")
run("parent")
run("down")
show("HEAD", "git branch --show-current")

section "up lists a detached root alongside the trunk's tracked children"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
gsq("untrack")
setup("git checkout -q main")
gsq("create other"); commit("o.txt", "o1")
setup("git checkout -q main")
run("tree")
run("up")

section "up offers a detached root only from the trunk its stack rests on"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
gsq("untrack")
run("tree")
setup("git checkout -q main")
run("up")
setup("git checkout -q develop")
run("up")
show("HEAD", "git branch --show-current")

# `down` dies on the missing ref before it reaches the note.
section "parent notes a parent whose ref is gone"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("git checkout -q feat-b")
run("tree")
run("parent")
run("down")

# Naming a branch is not a silent jump, so `up m-b` still reaches across (#85, #91).
section "up <name> reaches another trunk's detached root; the menu still refuses it"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git checkout -q main")
gsq("create m-a"); commit("a.txt", "a1")
gsq("create m-b"); commit("b.txt", "b1")
setup("git checkout -q m-a")
gsq("untrack")
setup("git checkout -q develop")
run("tree")
run("up")
run("up m-b")
show("HEAD", "git branch --show-current")

# Side by side, since the two have to agree (#91). Without `d-b`, drawing everything
# under the primary trunk -- also the fallback -- would pass.
section "tree and up agree on which trunk a detached root belongs to"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git checkout -q main")
gsq("create m-a"); commit("a.txt", "a1")
gsq("create m-b"); commit("b.txt", "b1")
setup("git checkout -q m-a")
gsq("untrack")
setup("git checkout -q develop")
gsq("create d-a"); commit("da.txt", "da1")
gsq("create d-b"); commit("db.txt", "db1")
setup("git checkout -q d-a")
gsq("untrack")
setup("git checkout -q develop")
run("tree")
run("up")
show("HEAD", "git branch --show-current")
setup("git checkout -q main")
run("up")
show("HEAD", "git branch --show-current")

# Deleted with `update-ref`, so the config outlives the ref. Offered, the checkout
# would die in git's own words.
section "up refuses a detached root whose ref no longer exists (a phantom node)"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
gsq("untrack")
setup("git checkout -q main")
setup("git update-ref -d refs/heads/feat-b")
run("tree")
run("up")

# Created in reverse order, so that an unsorted menu would show it.
section "up orders a trunk's tracked child before its detached roots, sorted"
new_repo
gsq("create main-child"); commit("mc.txt", "1")
setup("git checkout -q main")
gsq("create zzz-a"); commit("za.txt", "1")
gsq("create zzz-b"); commit("zb.txt", "1")
setup("git checkout -q zzz-a")
gsq("untrack")
setup("git checkout -q main")
gsq("create aaa-a"); commit("aa.txt", "1")
gsq("create aaa-b"); commit("ab.txt", "1")
setup("git checkout -q aaa-a")
gsq("untrack")
setup("git checkout -q main")
run("tree")
run("up")

section "up <name> refuses a detached root whose ref no longer exists too"
new_repo
gsq("create feat-a")
gsq("create feat-b")
setup("git checkout -q main")
gsq("create live")
setup("git checkout -q main && git config branch.feat-b.stackParent ghost")
setup("git update-ref -d refs/heads/feat-b")
run("up feat-b")

section "down ignores an anchor that is not registered"
new_repo
setup("git branch wt-x")
gsq("create feat-a")
setup("git config branch.feat-a.stackAnchor wt-x")
run("down")
show("HEAD", "git branch --show-current")

section "up refuses to jump from a stack branch to a detached stack"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b")
setup("git checkout -q main")
gsq("create other"); gsq("create other-top")
gsq("parent other")
setup("git config --unset branch.other.stackParent")
setup("git checkout -q feat-a")
run("tree")
run("up other-top")

section "up and down say why git refused the checkout, and stay"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
setup("echo mine > b.txt")
run("up")
show("HEAD", "git branch --show-current")
setup("rm b.txt && echo mine > a.txt")
run("down")
show("HEAD", "git branch --show-current")
