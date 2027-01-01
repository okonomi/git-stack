# frozen_string_literal: true

# create <name> [parent]: stacking on a branch without checking it out first.

require_relative "support/helper"

def recorded(branch)
  show("HEAD", "git branch --show-current")
  show("#{branch} parent", "git config --get branch.#{branch}.stackParent")
  show("#{branch} commits", "git log --format=%s #{branch} | tr '\\n' ' '")
end

section "create on a named parent, from another branch"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
run("create feat-b feat-a")
recorded("feat-b")
show("feat-b base == feat-a", 'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse feat-a)" && echo yes || echo no')

# git refuses to check out main here, which is why it is named instead.
section "create on a trunk another worktree holds"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git worktree add -q #{wt} main")
run("create feat-b main")
recorded("feat-b")

section "create on a named parent works from a detached HEAD"
new_repo
setup("git checkout -q --detach")
run("create feat-a")
run("create feat-a main")
recorded("feat-a")

section "create on a named anchor stacks on its trunk and joins the anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
run("create feat-a wt-x")
recorded("feat-a")
show("feat-a anchor", "git config --get branch.feat-a.stackAnchor")
show("wt-x used", "git config --get branch.wt-x.stackAnchorUsed")

section "create refuses a parent that is not a branch, and makes nothing"
new_repo
setup("git tag v1")
run("create feat-a nope")
run("create feat-a v1")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# main tracks origin/main, which is one commit ahead.
def trunk_behind_origin
  new_repo
  add_origin
  commit("m.txt", "m2")
  setup("git push -q -u origin main")
  setup("git reset -q --hard HEAD~1")
end

section "create on a named trunk starts from the local branch by default"
trunk_behind_origin
run("create feat-a main")
recorded("feat-a")

section "with stack.trunkUpstream, create on a named trunk starts from its upstream"
trunk_behind_origin
setup("git config stack.trunkUpstream true")
run("create feat-a main")
recorded("feat-a")
show("feat-a base == origin/main", 'test "$(git config --get branch.feat-a.stackBase)" = "$(git rev-parse origin/main)" && echo yes || echo no')
# origin/main as its upstream would aim a plain `git push` at the trunk.
show("feat-a upstream", "git config --get branch.feat-a.merge")
run("tree")

# No trunk to detect: only `create` with a trunk to resolve may ask for one.
section "create without a parent needs no trunk"
new_repo
setup("git branch -m main topic")
run("create feat-a")
recorded("feat-a")

section "create without a name shows the usage"
new_repo
run("create")

# git's own words for a bad name differ between versions, so only the state shows.
section "a create that git refuses records nothing"
new_repo
gsq("create bad..name")
show("recorded", "git config --get-regexp '^branch\\.bad' || echo nothing")

section "create on an anchor stacks on the trunk the anchor rests on"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
setup("git checkout -q -b wt-x")
gsq("anchor wt-x")
run("create feat-a")
recorded("feat-a")

# HEAD names main before main exists.
section "create needs a commit to stack on"
$repo = new_dir
$real = gval("pwd -P")
setup("git init -q -b main")
run("create feat-a")
show("recorded", "git config --get-regexp '^branch\\.feat-a' || echo nothing")
show("HEAD", "git symbolic-ref --short HEAD")
