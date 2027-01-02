# frozen_string_literal: true

# multiple trunks: how the list is read, kept live, edited one name at a time
# (plant/fell), and treated as a set of roots.

require_relative "support/helper"

# Validating input cannot prevent this; read as-is, `tree` would draw the trunk twice
# (#83).
section "an already-duplicated trunk list is deduped on read"
new_repo
gsq("init main")
gsq("create feat-a")
setup("git config --add stack.trunk main")
show("stack.trunk (raw config)", "git config --get-all stack.trunk | tr '\\n' ' '")
run("tree")

section "sync re-detects a renamed trunk instead of reparenting onto its old name"
new_repo
setup("git branch -m main master")
gsq("init master")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
# as a merged-and-cleaned-up PR would leave it, with the trunk renamed too
setup("git checkout -q master")
setup("git branch -m master main")
setup("git branch -D feat-a")
setup("git checkout -q feat-b")
run("sync")
show("stack.trunk", "git config --get-all stack.trunk")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind main", "git rev-list --count feat-b..main")

section "a vanished secondary trunk is dropped from the trunk list"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git branch -D develop")
run("tree")
show("stack.trunk", "git config --get-all stack.trunk")
run("tree")

# develop comes first, so that its place in the list shows.
section "a renamed trunk keeps its stacks and its place"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init develop main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git branch -m develop dev && git branch -m dev next")
run("tree")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")
run("tree")

section "also when nothing else could be detected"
new_repo
gsq("init main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git branch -m main base")
run("tree")

section "plant and fell go by the new name"
new_repo
setup("git branch release && git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git branch -m develop next")
run("plant release")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")
setup("git branch -m next last")
run("fell last")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

# old was called develop before the trunk was made.
section "a deleted trunk is not taken for a branch that had its name before"
new_repo
setup("git branch develop && git branch -m develop old")
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git branch -D develop")
run("tree")

section "a trunk that is gone with no replacement is an error, and config is kept"
new_repo
gsq("init main")
setup("git branch -m main feature")
run("tree")
show("stack.trunk", "git config --get-all stack.trunk")

# `for-each-ref refs/heads/main` also matches `refs/heads/main/wip`, so testing for
# any output would store `main` in a repo without it.
section "a branch one level down does not stand in for its parent name"
new_repo
setup("git branch -m main main/wip")
run("tree")
show("stack.trunk (nothing stored)", "git config --get-all stack.trunk")

section "tree renders each trunk as its own root"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q develop")
gsq("create feat-d"); commit("d.txt", "d1")
run("tree")

# Indexed, the empty parent would draw feat-d as a root measured against main (#73).
# Two entries, so the empty one is not the last `--get-regexp` line, whose trailing
# space is stripped.
section "an emptied stackParent is read as untracked, not as the primary trunk"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git checkout -q -b feat-d"); commit("x.txt", "x1")
setup("git config branch.feat-d.stackParent ''")
# not stripped, it would be a parent named " "
setup("git checkout -q -b feat-w develop"); commit("w.txt", "w1")
setup("git config branch.feat-w.stackParent ' '")
setup("git checkout -q main")
gsq("create feat-m"); commit("m.txt", "m1")
show("feat-d stackParent is empty", "git config --list | grep -c '^branch\\.feat-d\\.stackparent=$'")
show("feat-w stackParent is blank", "git config --list | grep -c '^branch\\.feat-w\\.stackparent= $'")
# neither feat-d nor feat-w may be drawn
run("tree")
setup("git checkout -q feat-d")
run("parent")
run("track")
run("tree")

section "restack stops at the secondary trunk it rests on"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop")
gsq("create feat-d"); commit("d.txt", "d1")
gsq("create feat-d2"); commit("d2.txt", "d2")
setup("git checkout -q develop"); commit("dev.txt", "dev2")
setup("git checkout -q feat-d")
run("restack")
show("feat-d parent", "git config --get branch.feat-d.stackParent")
show("feat-d behind develop", "git rev-list --count feat-d..develop")
show("feat-d2 behind feat-d", "git rev-list --count feat-d2..feat-d")

section "down and parent treat every trunk as a bottom"
new_repo
setup("git branch develop main")
gsq("init main develop")
# trunks are peers: no fallback to the primary
setup("git checkout -q develop")
run("down")
show("HEAD", "git branch --show-current")
run("parent")
setup("git checkout -q main")
run("down")
run("parent")
setup("git checkout -q develop")
gsq("create feat-d")
run("parent")
run("down")
show("HEAD", "git branch --show-current")

# Onto main, the heal would drop develop's d1 from feat-b, so the ref is checked and
# not only the config. main is advanced so that a wrong trunk really would move
# feat-b.
section "sync heals an orphan onto the trunk its stack rests on"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q develop")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q feat-b")
run("sync")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind develop", "git rev-list --count feat-b..develop")
puts "feat-b contains d1: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' d1$' || true`.strip}"

section "sync still heals a main-based orphan onto main when a second trunk exists"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git checkout -q main")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("git checkout -q feat-b")
run("sync")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")

section "a stack left only in config is drawn under the primary trunk"
new_repo
setup("git branch develop")
gsq("init main develop")
setup("git config branch.ghost.stackParent gone")
run("tree")

# The count fails against develop, whose commit cannot be read; main's succeeds.
section "a trunk whose history cannot be read leaves the nearest one unknown"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
setup("git checkout -q main && git checkout -q -b feat-a"); commit("a.txt", "a1")
setup("rm -f .git/objects/$(git rev-parse develop | sed 's|^..|&/|')")
run("track")

# Honoured, `restack` would rebase a shared trunk. main is advanced so that it really
# would move develop.
section "a trunk's recorded parent is ignored by tree and restack"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
gsq("create feat-d"); commit("f.txt", "f1")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q develop")
setup("git config branch.develop.stackParent main")
show("develop before", "git rev-parse develop")
run("tree")
run("restack")
show("develop after", "git rev-parse develop")
show("feat-d stackParent", "git config --get branch.feat-d.stackParent")

# --- editing the list: plant / fell -----------------------------------------

# A dead name carried across the write would look confirmed in the summary.
section "plant drops a dead trunk from the list it writes"
new_repo
setup("git branch develop main")
setup("git branch release main")
gsq("init main develop")
setup("git branch -D develop")
run("plant release")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

section "plant adds a trunk without re-typing the list, and fell removes one"
new_repo
setup("git branch develop main")
setup("git branch release main")
gsq("init main")
run("plant develop")
run("plant release")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")
run("tree")
# the primary stays first: ties between trunks go to it
run("fell develop")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# A listing that registered `main` would turn the next `plant my-base` into "main,
# my-base". The second half runs that pair.
section "plant and fell report the list with no arguments, and register nothing"
new_repo
setup("git branch develop main")
gsq("init main develop")
run("plant")
run("fell")
new_repo
setup("git branch my-base main")
run("plant")
show("stack.trunk (still unwritten)", "git config --get-all stack.trunk")
run("plant my-base")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

section "plant and fell reject a name the list already answers for"
new_repo
setup("git branch develop main")
gsq("init main")
run("plant main")
run("plant nope")
run("plant develop develop")
run("fell develop")
run("fell main main")
show("stack.trunk (unchanged)", "git config --get-all stack.trunk | tr '\\n' ' '")

# Detection would plant `main` beside the name typed, and dies in a repo without
# main/master.
section "plant on a repo that never ran init does not pull in a detected trunk"
new_repo
setup("git branch my-base main")
run("plant my-base")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

# Detection answers `main` again, so only the message tells this from a silent no-op.
section "felling the last trunk leaves the next command to auto-detect"
new_repo
gsq("init main")
run("fell main")
show("stack.trunk (unset)", "git config --get-all stack.trunk")
run("tree")
show("stack.trunk (re-detected)", "git config --get-all stack.trunk")

# Written back raw, the remainder (`develop`, deleted) would read as empty, re-detect,
# and put `main` straight back.
section "fell is not undone by a remainder of dead trunks"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git branch -D develop")
run("fell main")
show("stack.trunk (unset, not 'develop')", "git config --get-all stack.trunk")
run("tree")

# Not the typo's message: `tree` does call this branch a trunk.
section "fell refuses a trunk that is auto-detected rather than registered"
new_repo
setup("git branch my-base main")
run("fell main")
run("plant my-base")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

# The "no longer exists" note must print once.
section "fell removes a trunk whose branch is already gone"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git branch -D develop")
run("fell develop")
show("stack.trunk", "git config --get-all stack.trunk | tr '\\n' ' '")

# Every other command dies here. Checked against the live list, `fell` would refuse
# the one name in config.
section "fell works on the repo where a dead trunk cannot be pruned"
new_repo
gsq("init main")
setup("git branch -m main feature")
run("tree")
run("fell main")
show("stack.trunk (unset)", "git config --get-all stack.trunk")
run("plant feature")
run("tree")

section "a stack on a felled trunk keeps its parent and is drawn as a detached root"
new_repo
setup("git branch develop main")
gsq("init main develop")
setup("git checkout -q develop"); commit("d.txt", "d1")
gsq("create feat-d"); commit("f.txt", "f1")
setup("git checkout -q main")
run("tree")
run("fell develop")
show("feat-d stackParent", "git config --get branch.feat-d.stackParent")
run("tree")

section "planting a tracked branch promotes it, and felling it puts it back"
new_repo
gsq("init main")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
run("plant feat-a")
show("feat-a stackParent (kept)", "git config --get branch.feat-a.stackParent")
run("tree")
run("fell feat-a")
run("tree")

section "plant and fell leave a trunk whose branch is gone out of the list"
new_repo
setup("git branch develop")
gsq("init main develop")
setup("git branch -D develop")
run("plant")
run("fell")

section "with no trunk to detect, plant and fell say so and tree stops"
new_repo
setup("git branch -m topic")
run("plant")
run("fell")
run("tree")

# The release gives main every commit of develop, so that counting them no longer tells
# the two apart, and main is the primary trunk. develop has moved on since. The block
# merges feat-a into develop: with a merge commit, feat-b does not part from develop on
# a commit made there.
def after_release
  new_repo
  setup("git checkout -q -b develop"); commit("d.txt", "d1")
  gsq("init main develop")
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q develop")
  yield
  setup("git branch -D feat-a")
  setup("git checkout -q main && git merge -q --no-ff -m release develop")
  setup("git checkout -q -b by-hand develop"); commit("h.txt", "h1")
  setup("git checkout -q develop"); commit("d2.txt", "d2")
end

section "after develop was merged into main, its stacks still go onto develop"
after_release { setup("git merge -q --no-ff -m merge-a feat-a") }
setup("git checkout -q feat-b")
run("sync")
setup("git checkout -q by-hand")
run("track")

section "also when the deleted parent was squashed"
after_release { setup("git merge -q --squash feat-a >/dev/null && git commit -qm squash-a") }
setup("git checkout -q feat-b")
run("sync")

section "main merged back into develop leaves the stacks of main there"
new_repo
setup("git branch develop")
gsq("init develop main")
commit("m.txt", "m1")
gsq("create fix-a"); commit("a.txt", "a1")
gsq("create fix-b"); commit("b.txt", "b1")
setup("git checkout -q main && git merge -q --no-ff -m merge-a fix-a && git branch -D fix-a")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git merge -q --no-ff -m back main")
setup("git checkout -q fix-b")
run("sync")
