# frozen_string_literal: true

# Name resolution: a tag shadowing a branch name, and names whose spelling is not the
# one git stores.
#
# The user cannot correct a name they never typed (`origin/HEAD`, HEAD, a stored
# trunk), so it is resolved to git's spelling rather than trusted or refused (#106,
# #108). On a case-sensitive filesystem most of the spelling sections pass trivially.

require_relative "support/helper"

# Silent when broken: detection falls past the remote's answer and records `main`.
# Fails on a case-sensitive filesystem too, where `refs/remotes/origin/Develop` is
# simply another ref.
section "init resolves the remote's default branch to the spelling git stores"
new_repo
setup("git branch develop main")
setup("git update-ref refs/remotes/origin/Develop develop")
setup("git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/Develop")
run("init")
show("stack.trunk", "git config --get stack.trunk")

# `show-ref --verify refs/heads/Main` succeeds beside `main` on a case-insensitive
# filesystem, and one branch would become two trunks (#83).
section "init rejects a trunk whose spelling is not the stored refname"
new_repo
run("init main Main")

# A loose check would draw a phantom `Main (trunk)` and cut the real stack adrift.
section "a trunk whose stored spelling is not the refname is not live"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git config --add stack.trunk Main")
run("tree")
show("stack.trunk (re-detected)", "git config --get-all stack.trunk")

# Renamed via a third name because `git branch -m main Main` fails on a
# case-insensitive filesystem.
section "trunk auto-detect will not store a name the refs do not have"
new_repo
setup("git branch -m main tmp-rename && git branch -m tmp-rename Main")
run("tree")
show("stack.trunk (nothing stored)", "git config --get-all stack.trunk")

# `%(refname:short)` answers `heads/feat-a` here. A scan by it would flag feat-b's
# parent as missing, and `sync` would reparent feat-b onto trunk.
section "tree keeps a branch whose name collides with a tag"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git tag feat-a") # tag sharing feat-a's name triggers the %(refname:short) disambiguation
run("tree")

# Read bare, `main..feat-b` measures the tag on main, counts 0, and main wins: `up`
# would check a develop stack out from main, and `sync` rebase onto it.
section "trunk detection ignores a tag sharing a branch's name"
new_repo
setup("git branch develop main")
gsq("init main develop")
# without d1, main and develop would be equally near
setup("git checkout -q develop"); commit("d.txt", "d1")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
# feat-b is now a detached root, which `up` places by history
setup("git checkout -q feat-a"); gsq("untrack")
setup("git tag feat-b main")
setup("git checkout -q main")
run("tree")
# only the tag could put feat-b here
run("up")
show("HEAD", "git branch --show-current")
# git's own ambiguity warning on the checkout stays: it lands on the branch
setup("git checkout -q develop")
run("up")
show("HEAD", "git branch --show-current")
# Run from develop, so that the HEAD-reading hazard below cannot hide this one.
setup("git branch -D feat-a")
setup("git checkout -q develop")
run("sync")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
# refs/heads on both ends, or this check reads the tag too
show("feat-b behind/ahead of develop",
     "git rev-list --left-right --count refs/heads/develop...refs/heads/feat-b")

# `--short` answers `heads/feat-a` here (#93). Read that way, `untrack` would remove
# nothing, `track` write keys no reader looks at and `create` record a non-branch
# parent, all reporting success, until `sync` drops commits. Hence the whole session.
section "commands read HEAD past a tag sharing the branch's name"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git tag feat-a")
run("tree")
# it reports success either way; the next line is the assertion
run("untrack")
show("feat-a stackParent after untrack", "git config --get branch.feat-a.stackParent")
run("track")
# anything but `branch.feat-a.*` is a leak
show("stack config keys", "git config --get-regexp '^branch\\..*stack' | sort")
gsq("create feat-b"); commit("b.txt", "b1")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
run("tree")
# healed onto trunk, feat-b would lose a1
run("sync")
show("feat-b stackParent after sync", "git config --get branch.feat-b.stackParent")
setup("git checkout -q feat-a")
run("drop")

section "a detached HEAD is still detached without --short"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q --detach")
run("parent")
run("tree")

# `.git/HEAD` says `Feat-A` for the branch `feat-a` (#106). On a case-sensitive
# filesystem the checkout fails and the transcript is the same.
section "HEAD spelled differently from the ref still names the branch"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q Feat-A")
run("tree")
run("track")
show("stack config keys", "git config --get-regexp '^branch\\..*stack' | sort | tr '\\n' ' '")
run("drop")

# `for-each-ref --ignore-case` folds ASCII only, so it would pass the section above
# and fail this one.
section "HEAD spelled differently outside ASCII still names the branch"
new_repo
gsq("create feat-ä"); commit("a.txt", "a1")
setup("git checkout -q feat-Ä")
run("tree")
run("track")
show("stack config keys", "git config --get-regexp '^branch\\..*stack' | sort | tr '\\n' ' '")
run("drop")

# Given a bare name, `merge-base` and `rebase --onto` would replay feat-b onto the tag
# on main, and a1/a2 would vanish with exit 0 (#96).
section "restack replays onto the parent branch, not a tag that shadows it"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
setup("git tag feat-a main") # tag on main sharing the PARENT's name
setup("git checkout -q feat-b")
run("restack")
# a1 and a2 must still be under b1
show("feat-b commits", "git log --format=%s refs/heads/feat-b | tr '\\n' ' '")
show("feat-b stackBase == feat-a tip",
     'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse refs/heads/feat-a)" && echo yes || echo no')

# A base recorded at the tag would be below the real fork, and a later restack would
# replay from there. The restack above never reaches this `merge-base`.
section "reparenting anchors the base to the parent branch, not a tag that shadows it"
new_repo
# without m1, both merge-bases would be the same commit
commit("m.txt", "m1")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q -b feat-c main"); commit("c.txt", "c1")
setup("git tag feat-a main~1")
run("parent feat-a")
show("feat-c stackBase == merge-base(feat-c, feat-a)",
     'test "$(git config --get branch.feat-c.stackBase)" = "$(git merge-base refs/heads/feat-c refs/heads/feat-a)" && echo yes || echo no')
