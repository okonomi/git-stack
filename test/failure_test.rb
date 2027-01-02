# frozen_string_literal: true

# When git refuses: git-stack says why in git's words, calls only a conflict a
# conflict, and does not start what it cannot finish.

require_relative "support/helper"
require_relative "support/fake_git"

# main -> feat-a -> feat-b, with main one commit ahead and feat-b checked out.
def stack_behind_main
  new_repo
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q main")
  commit("m.txt", "m2")
  setup("git checkout -q feat-b")
end

def behind(branch)
  show("#{branch} behind main", "git rev-list --count #{branch}..main")
end

section "create says why git refused the branch, and records nothing"
new_repo
setup("git branch topic")
run("create topic/x")
show("topic/x config", "git config --get-regexp '^branch\\.topic/x\\.'")

section "create makes no branch when its parent cannot be recorded"
new_repo
setup("chmod a-w .git")
run("create feat-a")
setup("chmod u+w .git")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

section "restack refuses uncommitted changes before moving anything"
stack_behind_main
setup("(echo dirty > b.txt)")
run("restack")
behind("feat-a")
show("change kept", "cat b.txt")
show("HEAD", "git branch --show-current")

section "sync refuses them too, before healing an orphan"
stack_behind_main
setup("git branch -D feat-a")
setup("(echo dirty > b.txt)")
run("sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "uncommitted changes do not matter when nothing moves"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("(echo dirty > a.txt)")
run("restack")

# feat-b is behind main but not behind develop, where its history puts it.
section "nor when the trunk an orphan goes to has nothing new for it"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -f develop feat-a && git branch -D feat-a")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q feat-b && echo dirty | tee b.txt")
run("sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "an untracked file does not count as an uncommitted change"
stack_behind_main
setup("(echo new > new.txt)")
run("restack")
behind("feat-b")

# Autostash would pop the change on feat-a, the first branch replayed, not on feat-b.
section "rebase.autoStash does not let uncommitted changes through"
stack_behind_main
setup("git config rebase.autoStash true")
setup("(echo dirty > b.txt)")
run("restack")
show("change kept", "cat b.txt")

section "drop refuses uncommitted changes before splicing"
stack_behind_main
setup("(echo dirty > b.txt)")
run("drop feat-a")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "drop with nothing to replay ignores uncommitted changes"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("(echo dirty > b.txt)")
run("drop feat-a")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "a rebase that never started is not called a conflict"
stack_behind_main
setup("(printf '#!/bin/sh\\necho \"feat-a is frozen\" >&2\\nexit 1\\n' > .git/hooks/pre-rebase)")
setup("chmod +x .git/hooks/pre-rebase")
run("restack")
show("rebase left behind", "test -d .git/rebase-merge && echo yes || echo no")

# A hook stands in for a git that translates "hint:", which not every machine has: like
# git, it leaves the hint out when told to.
section "git's hints are left out in any language"
stack_behind_main
setup("(printf '#!/bin/sh\\necho \"feat-a is frozen\" >&2\\n[ \"$GIT_ADVICE\" = 0 ] || echo \"ヒント : git rebase --no-verify\" >&2\\nexit 1\\n' > .git/hooks/pre-rebase)")
setup("chmod +x .git/hooks/pre-rebase")
run("restack")

# `git status` does not show a skip-worktree change, so only the checkout trips on it.
section "a fast-forward stopped by a hidden local change says which file"
new_repo
setup("git branch standby")
setup("git config branch.standby.stackParent main")
gsq("create feat-x")
setup("git config branch.feat-x.stackParent standby")
setup("git checkout -q main")
commit("file.txt", "m2")
setup("git checkout -q feat-x")
setup("git update-index --skip-worktree file.txt")
setup("(echo hidden > file.txt)")
run("restack")

# Stands in for a git too old, which prints the option it does not know and succeeds,
# and then for none at all.
section "a git that is too old or missing is named as the problem"
new_repo
fake_git("case $1 in --version) echo git version 2.25.1;; *) echo --path-format=absolute; echo .git;; esac; exit")
with_fake_git do
  run("tree")
  run("version | head -1")
end
fake_git("exit 127")
with_fake_git { run("tree") }

# A branch that could not be looked up must not read as deleted: even `tree` unregisters
# an anchor or a trunk whose branch is gone.
section "git failing to look up a branch changes no settings"
new_repo
setup("git branch standby && git branch develop")
gsq("init main develop")
gsq("anchor standby")
setup("git checkout -q standby")
gsq("create feat-a"); commit("a.txt", "a1")
settings = "git config --get-regexp '^stack\\.|stack(parent|anchor)$' | tr '\\n' ' '"
show("before", settings)
fake_git("case \"$*\" in for-each-ref*refs/heads/standby*) exit 128;; esac")
with_fake_git { run("tree") }
fake_git("case \"$*\" in for-each-ref*refs/heads/develop*) exit 128;; esac")
with_fake_git { run("tree") }
show("after", settings)

section "sync stops when it cannot list the branches or read the settings"
stack_behind_main
fake_git("case \"$*\" in *\"refs/heads/\") exit 128;; esac")
with_fake_git { run("sync") }
fake_git("case \"$*\" in config*--get-regexp*) exit 128;; esac")
with_fake_git { run("sync") }
behind("feat-a")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

# Fails the `nth` git command that matches `pattern`, and only that one: what follows
# would otherwise stop the run by itself.
def run_failing(pattern, nth, args)
  seen = "#{$repo}-seen"
  fake_git("case \"$*\" in #{pattern}) echo x >> '#{seen}'; [ $(wc -l < '#{seen}') = #{nth} ] && { echo 'fatal: made to fail' >&2; exit 128; };; esac")
  with_fake_git { run(args) }
end

# Unaware of the worktree, sync would move the anchor and leave its files behind, and the
# next commit there would take main's change back out.
section "sync does not move a branch when it cannot tell which worktree has it"
new_repo
setup("git branch standby")
gsq("anchor standby")
setup("git checkout -q standby")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q feat-a && git worktree add -q #{wt} standby")
run_failing("'worktree list'*", 1, "sync")
show("standby behind main", "git rev-list --count standby..main")
show("changes in its worktree", "git -C #{wt} status --porcelain")

# feat-a has no commits and was moved up to main by hand.
section "sync --prune does not take a branch for merged when it cannot tell"
new_repo
gsq("create feat-a")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git branch -f feat-a main"); commit("m2.txt", "m2")
setup("git checkout -q feat-a")
run_failing("'rev-list --first-parent'*", 1, "sync --prune")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

section "sync does not replay a branch whose recorded base it cannot read"
stack_behind_main
setup("git checkout -q main && git merge -q --squash feat-a")
setup("git commit -qm squashed")
setup("git checkout -q feat-b && git branch -D feat-a")
run_failing("'config --get branch.feat-b.stackBase'", 1, "sync")
gsq("sync")
show("HEAD", "git branch --show-current")
show("feat-b commits once it can", "git log --reverse --format=%s main..feat-b | tr '\\n' ' '")

# feat-a is checked out to be replayed, and its new base cannot be written.
section "restack goes back to the branch it was run on when it has to stop"
stack_behind_main
run_failing("'config branch.feat-a.stackBase'*", 1, "restack")
show("HEAD", "git branch --show-current")
run("restack")
behind("feat-b")

# The first count is the check for uncommitted changes, the second decides.
section "sync does not guess the trunk of an orphan"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -D feat-a")
run_failing("'rev-list --count refs/heads/feat-b --not refs/heads/develop'", 1, "sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "outside a repository, that is what is said"
$repo = new_dir
$real = gval("pwd -P")
run("tree")
