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
