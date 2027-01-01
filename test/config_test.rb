# frozen_string_literal: true

# config: reading what was written by hand, waiting out a lock another git holds,
# and giving up on one left behind.

require_relative "support/helper"

section "a config lock left behind is reported, not removed"
new_repo
gsq("init")
setup("touch .git/config.lock")
run("create feat-a")
show("lock still there", "test -e .git/config.lock && echo yes || echo no")

section "a config lock released during the retries is waited out"
new_repo
gsq("init")
setup("touch .git/config.lock")
setup("(sleep 0.3; rm -f .git/config.lock) &")
run("create feat-a")
show("feat-a parent", "git config --get branch.feat-a.stackParent")
show("feat-a base == main", 'test "$(git config --get branch.feat-a.stackBase)" = "$(git rev-parse main)" && echo yes || echo no')

section "a failed unset is not mistaken for the lock"
new_repo
gsq("create feat-a")
gsq("untrack")
# Both keys are gone now, so both unsets fail; neither may wait or die.
run("untrack")

# A read-only .git, as a sandbox makes it: the lock cannot be created, so there is
# none to wait for or remove.
section "an unwritable config is not mistaken for the lock"
new_repo
gsq("create feat-a")
setup("chmod a-w .git")
run("untrack")
setup("chmod u+w .git")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

# git neither overwrites nor unsets a key that is there twice, which only a hand can
# have written.
section "a write that git refuses stops the command"
new_repo
gsq("create feat-a")
setup("git config --add branch.feat-a.stackSync local && git config --add branch.feat-a.stackSync github")
run("mode local")
run("untrack")
show("mode", "git config --get branch.feat-a.stackSync")

# git-stack writes none of these spellings, and has to agree with git on them.
section "settings written by hand are read as git reads them"
new_repo
add_pushed_origin
gsq("create feat-a")
setup("(printf '[branch \"feat-a\"]\\n\\tSTACKSYNC = github\\n' >> .git/config)")
run("mode")
setup("git config stack.trunkUpstream on")
run("tree")
# Its second line looks like a record of its own.
setup("git config branch.other.stackParent \"$(printf 'x\\nbranch.feat-a.stackparent nope')\"")
run("parent")
# A byte no UTF-8 text has. git-stack never asks for this setting.
setup("git config user.note \"$(printf '\\377')\"")
run("parent")

# The lock would stop any write.
section "a setting that has its value already is not written again"
new_repo
gsq("create feat-a")
commit("a.txt", "a1")
gsq("create feat-b")
commit("b.txt", "b1")
setup("touch .git/config.lock")
run("restack")

section "a value from the user's config is still written to the repository"
new_repo
ENV["GIT_CONFIG_GLOBAL"] = "#{$repo}-global"
gsq("create feat-a")
setup("git config --global branch.feat-a.stackSync local")
run("mode local")
show("in the repository", "git config --local --get branch.feat-a.stackSync")
ENV.delete("GIT_CONFIG_GLOBAL")

# The hook plays another worktree, changing the base once `sync` has read the settings.
section "the stack base is read again right before a rebase"
new_repo
add_pushed_origin
gsq("create feat-a")
commit("a.txt", "a1")
setup("git config stack.trunkUpstream true")
setup("git clone -q #{origin} #{other}")
setup("git -C #{other} -c user.name=T -c user.email=t@example.com commit -q --allow-empty -m m1")
setup("git -C #{other} push -q origin main")
setup("(printf '#!/bin/sh\\ngit config --unset branch.feat-a.stackBase\\nexit 0\\n' > .git/hooks/reference-transaction)")
setup("chmod +x .git/hooks/reference-transaction")
run("sync")
