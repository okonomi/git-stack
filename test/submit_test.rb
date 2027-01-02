# frozen_string_literal: true

# submit: pushing the current stack, guarded by --force-with-lease.
#
# The remote is a bare repository beside the scenario's repo, and a second clone
# of it plays the teammate who pushes to the same branches.

require_relative "support/helper"

# A teammate's commit on `branch`, pushed to origin.
def push_from_other(branch, file, msg)
  setup("rm -rf #{other} && git clone -q #{origin} #{other}")
  setup("(cd #{other} && git config user.email o@example.com && git config user.name Other && " \
        "git checkout -q #{branch} && echo #{msg} > #{file} && git add #{file} && " \
        "git commit -qm #{msg} && git push -q origin #{branch})")
end

def remote_tip(branch)
  "git --git-dir=#{origin} rev-parse --verify --quiet refs/heads/#{branch} || echo none"
end

def same_as_remote(branch)
  "test \"$(git rev-parse #{branch})\" = \"$(#{remote_tip(branch)})\" && echo yes || echo no"
end

# main -> feat-a -> feat-b, plus a sibling stack `other-x`, all committed.
def stack_repo
  new_repo
  add_pushed_origin
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q main")
  gsq("create other-x"); commit("x.txt", "x1")
  setup("git checkout -q feat-b")
end

section "submit pushes every branch of the current stack, parents first"
stack_repo
run("submit")
show("feat-a on origin", same_as_remote("feat-a"))
show("feat-b on origin", same_as_remote("feat-b"))
show("other-x on origin (other stack)", remote_tip("other-x"))
show("feat-b upstream", "git rev-parse --abbrev-ref feat-b@{upstream}")
show("feat-a stackPushed == tip", 'test "$(git config --get branch.feat-a.stackPushed)" = "$(git rev-parse feat-a)" && echo yes || echo no')
show("HEAD", "git branch --show-current")

section "submit says which branches were up to date and which it pushed"
stack_repo
gsq("submit")
setup("git checkout -q feat-b"); commit("b2.txt", "b2")
run("submit")

section "submit force-pushes over its own last push"
stack_repo
gsq("submit")
setup("git checkout -q feat-a")
setup("echo a2 > a.txt && git commit -qa --amend -m a1-amended")
gsq("restack")
run("submit")
show("feat-a on origin", same_as_remote("feat-a"))
show("feat-b on origin", same_as_remote("feat-b"))

section "submit refuses to overwrite a branch someone else pushed to"
stack_repo
gsq("submit")
push_from_other("feat-a", "t.txt", "theirs")
setup("git checkout -q feat-a")
setup("echo a2 > a.txt && git commit -qa --amend -m a1-amended")
gsq("restack")
run("submit")
show("origin feat-a has their commit", "git --git-dir=#{origin} log --oneline feat-a | grep -c ' theirs$'")
show("feat-b on origin", same_as_remote("feat-b"))

section "a branch pushed outside git-stack leases against its remote-tracking ref"
stack_repo
setup("git push -q -u origin feat-a")
setup("git checkout -q feat-a")
setup("echo a2 > a.txt && git commit -qa --amend -m a1-amended")
run("submit")
show("feat-a on origin", same_as_remote("feat-a"))

section "an unrecorded branch whose remote moved since the last fetch is not pushed"
stack_repo
setup("git push -q -u origin feat-a")
push_from_other("feat-a", "t.txt", "theirs")
setup("git checkout -q feat-a")
setup("echo a2 > a.txt && git commit -qa --amend -m a1-amended")
run("submit")
show("origin feat-a has their commit", "git --git-dir=#{origin} log --oneline feat-a | grep -c ' theirs$'")

section "an unrecorded branch is not pushed over commits fetched but not integrated"
stack_repo
setup("git push -q -u origin feat-a")
push_from_other("feat-a", "t.txt", "theirs")
setup("git fetch -q origin")
setup("git checkout -q feat-a")
setup("echo a2 > a.txt && git commit -qa --amend -m a1-amended")
run("submit")
show("origin feat-a has their commit", "git --git-dir=#{origin} log --oneline feat-a | grep -c ' theirs$'")

section "submit pushes a branch renamed since its last push under the new name"
stack_repo
gsq("submit")
setup("git branch -m feat-b feat-new")
commit("b2.txt", "b2")
run("submit")
show("feat-new on origin", same_as_remote("feat-new"))
show("feat-b on origin", "test \"$(#{remote_tip("feat-b")})\" = none && echo no || echo yes")
show("feat-new upstream", "git rev-parse --abbrev-ref feat-new@{upstream}")
commit("b3.txt", "b3")
run("submit")

section "submit does not push a renamed branch over one of that name on the remote"
stack_repo
gsq("submit")
setup("git push -q origin main:refs/heads/feat-new")
setup("git branch -m feat-b feat-new")
run("submit")
show("feat-new on origin is theirs", "test \"$(#{remote_tip("feat-new")})\" = \"$(git rev-parse main)\" && echo yes || echo no")

section "submit does not bring back a branch deleted on the remote, and says so"
stack_repo
gsq("submit")
setup("git --git-dir=#{origin} update-ref -d refs/heads/feat-a")
run("submit")
show("feat-a on origin", remote_tip("feat-a"))
setup("git push -q origin feat-a")
run("submit")

# The name it has now was pushed, so the rename no longer explains why it is missing.
section "submit does not bring back a deleted branch that was once renamed"
stack_repo
gsq("submit")
setup("git branch -m feat-b feat-new")
gsq("submit")
setup("git --git-dir=#{origin} update-ref -d refs/heads/feat-new")
run("submit")
show("feat-new on origin", remote_tip("feat-new"))

# The server's own words come first in what git prints, and "Done" comes last.
section "submit says why the server refused a push"
stack_repo
setup("printf '#!/bin/sh\\necho policy says no >&2\\nexit 1\\n' > #{origin}/hooks/pre-receive && chmod +x #{origin}/hooks/pre-receive")
run("submit")
show("feat-a on origin", remote_tip("feat-a"))
show("feat-a stackPushed", "git config --get branch.feat-a.stackPushed || echo none")

section "submit says what a pre-push hook printed"
stack_repo
setup("printf '#!/bin/sh\\necho tests failed >&2\\nexit 1\\n' > .git/hooks/pre-push && chmod +x .git/hooks/pre-push")
run("submit")

section "submit says that the remote is not a repository"
stack_repo
setup("git remote set-url origin #{$repo}-nowhere.git")
run("submit")

section "submit pushes to remote.pushDefault when it is set"
stack_repo
setup("git init -q --bare -b main #{$repo}-fork.git")
setup("git remote add fork #{$repo}-fork.git")
setup("git config remote.pushDefault fork")
setup("git checkout -q feat-a")
run("submit")
show("feat-a on fork", %(test "$(git rev-parse feat-a)" = "$(git --git-dir=#{$repo}-fork.git rev-parse feat-a)" && echo yes || echo no))
show("feat-a on origin", remote_tip("feat-a"))

section "submit needs a remote"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
run("submit")

section "submit runs from a branch of a stack, not a trunk or an anchor"
new_repo
add_pushed_origin
setup("git branch wt-x")
gsq("anchor wt-x")
run("submit")
setup("git checkout -q wt-x")
run("submit")

section "submit refuses an untracked branch"
new_repo
add_pushed_origin
setup("git checkout -q -b loose")
run("submit")

section "submit leaves out a branch whose ref is gone"
stack_repo
setup("git checkout -q feat-a && git update-ref -d refs/heads/feat-b")
run("submit")

section "submit refuses an anchor that records a parent"
new_repo
add_pushed_origin
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x && git config branch.wt-x.stackParent main")
run("submit")
