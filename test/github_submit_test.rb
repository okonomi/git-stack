# frozen_string_literal: true

# github mode, submit side: opening a pull request per branch and keeping them
# in one GitHub stack.
#
# test/support/fake-gh stands in for `gh`, holding pull requests and stacks as
# files; `gh_state` prints them. A local bare repository is the remote.

require_relative "support/helper"
require_relative "support/fake_gh"

# A fresh repo with a remote, and a fresh fake GitHub behind it.
def github_repo
  new_repo
  ENV["FAKE_GH"] = new_dir
  add_pushed_origin
end

# main -> feat-a -> feat-b in github mode.
def github_stack
  github_repo
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("echo b2 > b2.txt && git add b2.txt && git commit -qm b2")
  gsq("mode github")
end

section "submit opens a pull request per branch, bottom first, and stacks them"
github_stack
run("submit")
gh_state

section "a second submit finds the pull requests and the stack"
github_stack
gsq("submit")
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
gsq("restack")
gh_calls
run("submit")
gh_calls
gh_state

section "submit extends the stack with a new branch on top"
github_stack
gsq("submit")
setup("git checkout -q feat-b")
gsq("create feat-c"); commit("c.txt", "c1")
run("submit")
gh_state

# GitHub keeps the remote branches unless told otherwise, so the pushes go through.
section "submit opens no second pull request for a merged branch"
github_stack
gsq("submit")
fake("merge 1")
fake("merge 2")
run("submit")
gh_state

section "a merged branch with commits since then gets a new pull request"
github_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("mode github")
gsq("submit")
fake("merge 1")
commit("a2.txt", "a2")
run("submit")
gh_state

section "submit retargets a pull request whose base is not its parent"
github_stack
fake("pr feat-b main")
run("submit")
gh_state

section "a pull request's body leaves out the commit's trailers"
github_repo
gsq("create feat-a")
setup("printf 'Add a.txt\n\nWhy it is needed.\n\nCo-Authored-By: Someone <someone@example.com>\nSigned-off-by: Test <test@example.com>\n' > .git/msg && " \
      "echo a1 > a.txt && git add a.txt && git commit -q -F .git/msg")
gsq("create feat-b")
setup("echo b1 > b.txt && git add b.txt && git commit -q -m 'Add b.txt' -m 'Refs: not a trailer block' -m 'Closing words.'")
gsq("mode github")
run("submit")
gh_state

# git prints log messages in the encoding these name, which Ruby then cannot read.
section "a commit message reaches GitHub whatever encoding git is set to print"
%w[commitEncoding logOutputEncoding].each do |setting|
  github_repo
  gsq("create feat-a")
  setup("echo a1 > a.txt && git add a.txt && git commit -q -m '機能を追加' -m '理由の説明。' -m 'Refs: 番号'")
  gsq("create feat-b"); commit("b.txt", "修正1"); commit("b.txt", "修正2")
  gsq("mode github")
  setup("git config i18n.#{setting} EUC-JP")
  run("submit")
  gh_state
end

section "submit leaves a GitHub stack that does not match, and says so"
github_stack
fake("pr feat-a main")
fake("pr feat-b feat-a")
fake("pr feat-x feat-a")
setup("#{$fake} api -X POST 'repos/{owner}/{repo}/stacks' -F 'pull_requests[]=1' -F 'pull_requests[]=3'")
run("submit")
gh_state

# main -> feat-a -> feat-b -> feat-c in github mode, submitted: pull requests #1 to #3
# in GitHub stack #4.
def submitted_three
  github_repo
  %w[feat-a feat-b feat-c].each { |name| gsq("create #{name}"); commit("#{name}.txt", name) }
  gsq("mode github")
  gsq("submit")
end

# GitHub changes no base within a stack, and takes a pull request into one only on top.
section "submit builds the GitHub stack anew when a branch left the middle"
submitted_three
gsq("drop feat-b")
run("submit")
gh_state
run("submit")

section "or left with its ref"
submitted_three
gsq("drop --delete feat-b")
run("submit")
gh_state

section "or left the top"
submitted_three
gsq("untrack")
setup("git checkout -q feat-b")
run("submit")
gh_state

%w[1 2 3].each do |number|
  section "submit builds the GitHub stack anew when ##{number} was closed"
  submitted_three
  fake("close #{number}")
  run("submit")
  gh_state
end

section "a closed pull request on top is left there while nothing is to change"
submitted_three
fake("close 3")
gsq("untrack")
setup("git checkout -q feat-b")
run("submit")
gh_state

section "a merged pull request stays in the GitHub stack it was merged in"
submitted_three
fake("merge 1")
setup("git config branch.feat-b.stackParent main && git config --unset branch.feat-a.stackParent")
setup("git checkout -q feat-c")
gsq("create feat-d"); commit("d.txt", "d1")
gsq("submit")
gsq("drop feat-b")
run("submit")
gh_state

# feat-x was neither pushed from here nor is it known here.
section "submit does not take a GitHub stack apart that holds someone else's pull request"
submitted_three
fake("pr feat-x feat-c")
setup("#{$fake} api -X POST 'repos/{owner}/{repo}/stacks/4/add' -F 'pull_requests[]=5'")
gsq("drop feat-b")
run("submit")
gh_state

section "nor one with a branch pushed from here that was never in a stack"
submitted_three
setup("git branch plain && git push -q origin plain")
fake("pr plain feat-c")
setup("#{$fake} api -X POST 'repos/{owner}/{repo}/stacks/4/add' -F 'pull_requests[]=5'")
gsq("drop feat-b")
run("submit")
gh_state

section "submit says when GitHub does not let go of a pull request"
submitted_three
fake("queue 1")
gsq("drop feat-b")
run("submit")
gh_state

section "a merged branch stops submit before the GitHub stack is taken apart"
submitted_three
fake("close 2")
fake("merge 1")
setup("git config branch.feat-b.stackParent feat-a")
run("submit")
gh_state

section "a branch with no commits cannot become a pull request"
github_repo
gsq("create feat-a")
gsq("mode github")
run("submit")
show("feat-a on origin", "git --git-dir=#{origin} rev-parse --verify --quiet refs/heads/feat-a || echo none")

section "a github stack has to rest on a trunk"
github_repo
gsq("create gone")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("mode github")
setup("git branch -D gone")
run("submit")
show("feat-a on origin", "git --git-dir=#{origin} rev-parse --verify --quiet refs/heads/feat-a || echo none")
setup("git branch plain main && git checkout -q plain"); commit("p.txt", "p1")
gsq("create feat-b"); commit("b.txt", "b1")
run("mode github")
show("feat-b stackSync", "git config --get branch.feat-b.stackSync || echo none")

section "a failing gh call stops submit with gh's message"
github_stack
fake("fail 'POST repos/{owner}/{repo}/stacks'")
run("submit")
gh_state

section "local mode submit never calls gh"
github_repo
gsq("create feat-a"); commit("a.txt", "a1")
run("submit")
gh_calls

section "mode github stacks the pull requests that already exist"
github_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
fake("pr feat-a main")
fake("pr feat-b feat-a")
run("mode github")
gh_state

# As `gh pr create` opens them: each onto the default branch.
section "mode github retargets a pull request that is not based on the branch below"
github_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
fake("pr feat-a main")
fake("pr feat-b main")
run("mode github")
gh_state

section "mode github builds the GitHub stack anew when the branches changed in local mode"
submitted_three
gsq("mode local")
gsq("drop feat-b")
run("mode github")
gh_state

# mode github restacks onto origin/main, so its commits are not the branch's own,
# though the local main lacks them.
section "commits the remote's trunk already has are not the branch's own"
github_repo
gsq("create feat-a")
commit("m.txt", "m2")
setup("git push -q origin feat-a:main")
gsq("mode github")
run("submit")

section "submit of a github stack needs gh, before it pushes anything"
github_stack
ENV["GIT_STACK_GH"] = "/nonexistent/gh"
run("submit")
ENV["GIT_STACK_GH"] = $fake
show("feat-a on origin", "git --git-dir=#{origin} rev-parse --verify --quiet refs/heads/feat-a || echo none")

section "restack of a github stack refuses uncommitted changes too"
github_stack
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git push -q origin main")
setup("git checkout -q feat-b && echo edit | tee b.txt")
run("restack")
