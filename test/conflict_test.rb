# frozen_string_literal: true
#
# A conflict stops the rebase where it is; resolving it and running the same
# command again finishes the rest.
# See test/support/helper.rb for how the harness works and how to regenerate the snapshot.

require_relative "support/helper"

# main -> feat-a -> feat-b -> feat-c, main and feat-a both changing shared.txt.
def conflicting_stack
  new_repo
  gsq("create feat-a"); commit("shared.txt", "from-a"); commit("a.txt", "a2")
  gsq("create feat-b"); commit("b.txt", "b1")
  gsq("create feat-c"); commit("c.txt", "c1")
  setup("git checkout -q main")
  commit("shared.txt", "from-main")
end

def resolve
  setup("(echo resolved > shared.txt) && git add shared.txt && GIT_EDITOR=true git rebase --continue")
end

def state
  show("rebase in progress", "test -d .git/rebase-merge && echo yes || echo no")
  show("HEAD", "git branch --show-current")
end

def stacked
  show("feat-c commits", "git log --format=%s feat-c | tr '\\n' ' '")
  show("bases are the parents' tips",
       'test "$(git config --get branch.feat-a.stackBase)" = "$(git rev-parse main)" && ' \
       'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse feat-a)" && ' \
       'test "$(git config --get branch.feat-c.stackBase)" = "$(git rev-parse feat-b)" && echo yes || echo no')
end

section "restack stops at a conflict, and re-running it finishes the stack"
conflicting_stack
setup("git checkout -q feat-c")
run("restack")
state
show("unmerged", "git diff --name-only --diff-filter=U")
run("restack")
resolve
state
setup("git checkout -q feat-c")
run("restack")
state
stacked

section "started from the branch that conflicts, there is nothing to check out"
conflicting_stack
setup("git checkout -q feat-a")
run("restack")

section "git rebase --abort puts the branch back"
conflicting_stack
setup("git checkout -q feat-c")
show("feat-a before", "git log --format=%s feat-a | tr '\\n' ' '")
gsq("restack")
setup("git rebase --abort")
state
show("feat-a after", "git log --format=%s feat-a | tr '\\n' ' '")

section "sync stops too, after its heal is recorded"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("shared.txt", "from-b")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main")
setup("git merge -q --squash feat-a")
setup("git commit -qm squash-a")
commit("shared.txt", "from-main")
setup("git branch -D feat-a")
setup("git checkout -q feat-c")
run("sync")
resolve
setup("git checkout -q feat-c")
run("sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")
show("feat-c commits", "git log --format=%s feat-c | tr '\\n' ' '")

section "the parent moving on before the re-run is still replayed cleanly"
conflicting_stack
setup("git checkout -q feat-c")
gsq("restack")
resolve
setup("git checkout -q main")
commit("m.txt", "m3")
setup("git checkout -q feat-c")
run("restack")
stacked

section "drop stops at a conflict and sends the user to restack"
new_repo
gsq("create feat-a"); commit("shared.txt", "from-a")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("shared.txt", "from-c")
setup("git checkout -q feat-a"); commit("shared.txt", "from-a-again")
run("drop feat-b")
state

# As when a commit cannot be signed: nothing to resolve, so nothing to stop for.
section "a rebase that stops without a conflict is still aborted"
conflicting_stack
setup("git checkout -q feat-c && git reset -q --hard feat-b")
setup("git checkout -q main && git reset -q --hard HEAD~1")
commit("m.txt", "m2")
setup("git checkout -q feat-c")
setup("(printf '#!/bin/sh\\necho \"no signature\" >&2\\nexit 1\\n' > .git/hooks/prepare-commit-msg)")
setup("chmod +x .git/hooks/prepare-commit-msg")
run("restack")
state
