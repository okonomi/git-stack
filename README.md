# git-stack

English | [日本語](README.ja.md)

Manage **stacked branches** with plain git — no server, no database, no
dependencies beyond `git` and `ruby`.

Stacked branches (a.k.a. stacked diffs) let you split a large change into a
chain of small, dependent branches:

```
main ─▶ feature-a ─▶ feature-b ─▶ feature-c
```

Each branch builds on the one below it. When you amend a branch near the
bottom, everything above it needs to be replayed — `git-stack` tracks the
parent of each branch and does that replay for you.

## Install

`git-stack` is a small Ruby program: `bin/git-stack.rb` is the entry point and
loads the rest from `lib/`. It shells out to `git` for everything (via
`system()` and backticks), so it needs nothing beyond `git` and a Ruby
interpreter.

### Homebrew

This repo doubles as its own Homebrew tap (`Formula/git-stack.rb`). Since the
repo isn't named `homebrew-git-stack`, tap it with an explicit URL:

```sh
brew tap okonomi/git-stack https://github.com/okonomi/git-stack
brew install git-stack
git stack help
```

There are no tagged releases yet, so the formula builds from the tip of `main`.
It compiles the program into a standalone native binary with Spinel (see below),
so the installed `git-stack` needs no Ruby runtime — only `git` at run time.
Because Spinel isn't packaged, the tap ships it as a sibling formula
(`Formula/spinel.rb`) that `git-stack` pulls in as a build dependency and
builds from a pinned source ref, so the first `brew install` takes a little
longer.

### Ruby script

Link it from anywhere on your `PATH` with a name starting with `git-` and git
will pick it up as the `git stack` subcommand:

```sh
ln -sf "$PWD/bin/git-stack.rb" /usr/local/bin/git-stack
git stack help
```

Keep the checkout: the link runs the script from there. A copy of
`bin/git-stack.rb` alone does not work, because it needs `lib/`.

(You can also run `ruby bin/git-stack.rb ...` directly from a checkout.)

### Native binary (Spinel)

The program is written in the subset of Ruby that
[Spinel](https://github.com/matz/spinel), Matz's ahead-of-time Ruby compiler,
accepts. This repo is a Spinel project (`spin.toml`), so its `spin` tool
compiles it straight to a standalone native executable — no Ruby
runtime needed at run time:

```sh
spin build                       # -> build/bin/git-stack (native binary)
install -m 0755 build/bin/git-stack /usr/local/bin/git-stack
git stack help

# or let spin place it on PATH for you:
spin install                     # copies it to ~/.local/bin
```

## Walkthrough

```sh
git checkout main

git stack create feature-a      # main -> feature-a, now on feature-a
# ... hack, commit ...

git stack create feature-b      # feature-a -> feature-b, now on feature-b
# ... hack, commit ...

git stack tree
#   main (trunk)
#     feature-a (1 commit(s))
#     * feature-b (1 commit(s))

# Address review feedback on the lower branch:
git stack down                  # back to feature-a
# ... amend, add a commit ...

git stack restack               # replay feature-b on the new feature-a
git stack up                    # back up to feature-b
```

Name the parent to stack on a branch without checking it out first — from a
detached HEAD, or when another worktree holds it and git refuses the checkout:

```sh
git stack create feature-c main # main -> feature-c, wherever you are
```

The parent may be any branch, a trunk or an anchor. A trunk named this way is
read as `restack` reads it: with `stack.trunkUpstream` on, the new branch starts
from `origin/main` as last fetched.

### Adopting existing branches

Already have a branch you want to fold into a stack?

```sh
git checkout my-existing-branch
git stack track main            # or any other branch as the parent
```

## Commands

| Command                 | Description                                                        |
| ----------------------- | ------------------------------------------------------------------ |
| `git stack init [branch...]` | Set (or auto-detect) the trunk branch(es).                    |
| `git stack plant [branch...]` | Add branch(es) to the trunks, keeping the rest. With no argument, list the trunks. |
| `git stack fell [branch...]`  | Remove branch(es) from the trunks; the branch itself is kept. With no argument, list the trunks. |
| `git stack anchor [branch...]` | Register branch(es) as anchors to stack on (see [Anchors](#anchors)). With no argument, list the anchors. |
| `git stack unanchor [branch...]` | Unregister anchor(s); their stacks stay on the trunk. |
| `git stack create <name> [parent]` | Create `<name>` stacked on `[parent]` (or the current branch). (aliases: `b`, `branch`) |
| `git stack tree`          | Show the stack as a tree. (aliases: `ls`, `list`)               |
| `git stack up [child]`    | Check out the branch stacked on the current one.                |
| `git stack down`          | Check out the current branch's parent.                          |
| `git stack parent [branch]` | Show or set the parent of the current branch.                 |
| `git stack track [parent]`  | Track the current branch on top of `[parent]` (or trunk).     |
| `git stack untrack`       | Stop tracking the current branch in a stack.                    |
| `git stack drop [branch]` | Splice `[branch]` (or the current branch) out of the stack, reconnecting its children to its parent. (`--delete` also removes the branch) |
| `git stack restack`       | Rebase the whole stack so each branch sits on its parent.       |
| `git stack sync [--all] [--prune]` | Drop the branches already merged into the trunk, restack the current stack, and reparent every branch whose parent was deleted onto trunk — wherever in the repository it sits. `--prune` also deletes the merged branches. In an [anchor](#anchors), restack all of its stacks, heal only its orphans (`--all`: every orphan), and fast-forward the anchor. |
| `git stack mode [local\|github]` | Show or set the current stack's sync-mode (see [Sync-mode](#sync-mode)). |
| `git stack submit`        | Push every branch of the current stack, parents first, with `--force-with-lease` (see [Pushing](#pushing)). |
| `git stack merge`         | Ask GitHub to merge the current branch's pull request and those below it, then return (github mode). |
| `git stack version`       | Show the git-stack version and the Spinel build revision.       |
| `git stack help`          | Show the built-in help.                                         |

## After a branch merges

Once a branch merges, `sync` takes it out of the stack: whatever was stacked on
it moves to its parent, and only the commits that have not landed are replayed.

```sh
git checkout main && git pull && git checkout feature-b

git stack sync
# 'feature-a': already in 'main'; dropped it from the stack
# the branches are kept; delete them with: git branch -D 'feature-a'
```

A branch counts as merged when it has commits of its own and the trunk already
has what they change, whether by a merge commit, a rebase merge or a squash
merge. git alone answers that; no pull request is looked up. It can miss a
squash merge when the trunk has since changed the same lines, and then the
rebase stops at a conflict: `git rebase --skip` each commit that has landed, and
run `sync` again. The branches themselves are kept unless you pass `--prune`, and `git stack track` puts back
one that was dropped by mistake.

### Taking a branch out with `drop`

To take one branch out yourself, `drop` it: this reconnects whatever was stacked
on it to its parent and restacks — *while the branch still exists*, so the
reconnection is exact:

```sh
git checkout main && git pull

git stack drop feature-a        # reparents feature-b onto main and restacks it
git branch -d feature-a         # delete the merged branch when you're ready
                                # (or `git stack drop feature-a --delete`)
```

`drop` touches the **stack graph only** — it never deletes the branch ref unless
you pass `--delete`, keeping every destructive act explicit and in your hands.
What happens to the branch's own commits depends on whether they have landed: a
merged branch's are left behind, while an unmerged branch's pass to its children,
which folds it into them.

The order matters. Reconnecting *before* deleting is what lets `drop` re-anchor a
child onto its true grandparent. Dropping `feature-b` from
`main → feature-a → feature-b → feature-c` reconnects `feature-c` onto
**`feature-a`**, because `feature-b`'s recorded parent is still readable at drop
time:

```sh
git stack drop feature-b        # feature-c is reparented onto feature-a
```

### Repairing orphans with `sync`

Contrast with `git stack untrack`, which just orphans the children, and with
`git stack sync`, which heals *after* a parent was already deleted and only ever
reconnects onto trunk (the grandparent link is gone by then). `sync` is still the
right tool when a branch was deleted out from under a stack — for example by a
PR merge that auto-deleted the remote branch — and you're repairing the orphans
after the fact:

```sh
git checkout main && git pull
git branch -d feature-a         # merged and deleted first

git stack sync                  # reparents the orphaned feature-b onto main
```

It heals every orphan in the repository, not just the stack you happen to be
standing in — so the `sync` `git stack tree` recommends beside an orphaned
branch repairs it from wherever you run it, no checkout first.

## Reading `tree`

`git stack tree` flags branches that have drifted from their parent:

```
  main (trunk)
    feature-a (2 commit(s))
      feature-b (needs restack: 1 behind)
```

A stack whose parent is no longer part of the tree — untracked, or merged and
deleted — is drawn as a root of its own rather than dropped from the picture,
with the reason on the row. It sits at the indent a trunk's own children get, so
the note is what tells you `restack` still replays it onto the recorded parent
(`feature-a` here) and not onto the trunk:

```
  main (trunk)
    feature-b (1 commit(s)) (parent 'feature-a' is untracked)
      feature-c (1 commit(s))
```

With more than one trunk, the trunk it is drawn under is the one its history
actually rests on, and that is the same trunk `git stack up` offers it from — so
a stack grown on `develop` is never drawn as though it belonged to `main`.

## Restack conflicts

If a rebase hits a conflict, `restack`, `sync` and `drop` stop with the rebase in
progress, as `git rebase` itself does. Resolve it and run the command again:

```sh
# fix the files `git status` lists, then git add them
git rebase --continue
git checkout <branch you were on> && git stack restack   # restacks the rest
```

There is no separate "continue" command: every run works out what is left from
the branches as they are, so branches already restacked are not touched again.
`git rebase --abort` puts the conflicting branch back where it was; the branches
below it stay restacked.

A conflict in a branch that another worktree holds is aborted there instead,
since someone may be working in it, and the message gives the command to run.

Uncommitted changes to tracked files stop `restack`, `sync` and `drop` before
anything moves, if a branch would be rebased in the current worktree. This holds
with `rebase.autoStash` too, which would restore the changes on whichever branch
is replayed first. When git refuses something else, its own message is shown.

## How it works

Each branch records two things in your repository's git config: its parent, and
the commit its parent sat at when the branch was stacked (its *base*):

```
branch.<name>.stackParent = <parent-branch>
branch.<name>.stackBase   = <sha>
```

The base marks where the branch's own commits begin, so `restack` replays
exactly those commits with `git rebase --onto <parent> <base>`. This is what
lets a stack survive a parent that was **squash-merged** into trunk and then
deleted: a plain `git rebase` would re-apply the parent's already-merged commits
(after squashing, their patch-ids no longer match, so git can't drop them) and
conflict, while `--onto` replays only the commits above the recorded base. If a
branch has no usable base (it predates this feature, or the recorded commit is
no longer in its history), or the base is at or below the merge-base of the
branch and its parent, `restack` runs a plain `git rebase <parent>`. That way git
still drops commits whose patches the parent already has, such as the old copies
left under a branch after its parent was rebased outside git-stack.

The bottom of every stack rests on a **trunk** (`main`/`master`), stored
as `stack.trunk`. Because everything lives in git config, there is no extra
state file to commit and nothing to keep in sync.

## Trunks

### Multiple trunks

Some workflows have more than one long-lived base branch — git-flow, for
example, uses both `main` and `develop`. `stack.trunk` is a multi-valued git
config key, so you can register several trunks and stack branches on whichever
one you like:

```sh
git stack init main develop     # both are trunks
git stack init                  # -> trunk(s): main, develop
```

Each trunk is a root in `git stack tree`, and `restack`/`sync` stop walking a
stack down when they reach any trunk.

`init` writes the **whole** list, so `plant` and `fell` edit it one name at a
time — no re-typing the names you're keeping, and no silently dropping one you
forgot to repeat:

```sh
git stack plant develop         # -> planted develop; trunk(s): main, develop
git stack fell develop          # -> felled develop; trunk(s): main
git stack plant                 # (no args) -> trunk(s): main
```

Neither touches a branch ref: `fell` unregisters the trunk and leaves the branch
alone, the way `drop` leaves a dropped branch alone. A branch stacked on a felled
trunk keeps its recorded parent, so nothing is orphaned and `restack` still
replays onto it — but the felled branch is untracked now, so `tree` draws that
stack as a root of its own until you `git stack track` it back into one.

With no arguments both just report the list, and — unlike `init` — register
nothing while doing it, so looking never changes what the next command does.

`plant` never auto-detects for you either: it starts from whatever is configured,
empty list included, so `plant my-base` on a fresh repo means exactly what
`init my-base` means. Planting appends, and the **first** trunk stays primary, so
a new trunk never displaces the tie-breaker a repo already relies on.

Felling the *last* trunk is allowed. It unsets the key, leaving the repo as it
was before `init` — so the next command falls back to auto-detection, and `fell`
tells you which branch that will be:

```sh
git stack fell main    # -> no trunk left -- the next command will auto-detect main
```

Which is the catch worth knowing: an auto-detected trunk is **not** a registered
one, so felling a trunk that detection would pick again just hands it back. To
change which branch a repo treats as its base, register the one you want:

```sh
git stack init my-base          # my-base is now the trunk
```

For the same reason `fell` refuses a trunk that is only auto-detected — there is
no registration to remove, and the command would report a success that changed
nothing. `git stack plant` (no arguments) is what tells the two apart:

```
trunk(s): main, develop                     # registered
trunk(s): main (auto-detected, not registered)
```

Trunks are peers, so the commands that need a trunk without one to follow —
`git stack track` with no argument, `git stack sync` reparenting a branch whose
parent was merged and deleted, `git stack drop` reconnecting the children of a
branch that sat directly on a trunk, and `git stack down`/`parent` on an
untracked branch — pick the trunk the branch's own history rests on: a stack
built on `develop` stays on `develop`. The **first** trunk you
register is the *primary* one, used as the tie-breaker when history can't
distinguish them (two trunks still pointing at the same commit). `sync` names
the trunk it picked, since it rewrites the branch as well as its config.

A registered trunk that is later renamed or deleted is dropped from the list on
the next command, with a note saying so — a name with no branch cannot be
rebased onto, and `sync` would otherwise record it as a branch's parent. (You can
also remove it outright with `git stack fell <name>` — the way to drop a dead
name without having to name a replacement.) If none of the registered trunks is
left, git-stack auto-detects one again (so renaming `master` to `main` just
works) and asks you to run `git stack init <branch>` only when there is nothing
to detect.

### Restacking onto the trunk's upstream

By default a branch whose parent is a trunk is restacked onto the **local**
trunk, so following the latest `main` means `git checkout main && git pull`
first. With worktrees that is often impossible: `main` stays checked out in
another worktree, and git refuses to update it from here.

```sh
git config stack.trunkUpstream true
```

makes such branches restack onto, and `tree` measure them against, the trunk's
upstream (`origin/main`) instead, and has `git stack sync` fetch that remote
first. One `sync` from any worktree then follows the remote trunk. `restack`
and `drop` use the upstream as it was last fetched and never fetch.

- `stackParent` still names the trunk (`main`); only the ref it resolves to
  changes. `git stack tree` shows it as `main (trunk, restacks onto
  origin/main)`.
- A trunk without an upstream (including every trunk in a repository with no
  remote) keeps its local branch. So does one whose upstream has not been
  fetched yet, with a warning.
- If the fetch fails (offline, say), `sync` warns and uses the upstream as last
  fetched.
- Commits that exist only on the local trunk (not yet pushed) are no longer
  under your stack's base.

It is off by default because it changes what an existing setup restacks onto,
and has `sync` touch the network. A github stack (see [Sync-mode](#sync-mode))
is the exception: it is merged into the trunk as GitHub sees it, so
`git stack mode github` sets `stack.trunkUpstream` to `true` when it is unset —
for the whole repository, as the setting is — and leaves an explicit `false`
alone with a warning. With `stack.defaultSync = github`, an unset
`stack.trunkUpstream` reads as `true`.

## Pushing

`git stack submit` pushes every branch of the current stack, parents first,
each to the same name on its remote. It opens no pull requests: create them
with `gh` or on the web, each based on the branch below it.

```sh
git stack submit
# submitting stack rooted at feature-a
# pushed feature-a to origin (new branch)
# pushed feature-b to origin (new branch)
# done.
```

The remote is the one git would pick for that branch (`branch.<name>.pushRemote`,
`remote.pushDefault`, then `branch.<name>.remote`), else `origin`, else the
repository's only remote. A branch with no upstream gets one.

Pushes are forced, since a restack rewrites history, but never blindly:

- After each push git-stack records the SHA it pushed in
  `branch.<name>.stackPushed`, and the next push is
  `--force-with-lease=refs/heads/<name>:<that SHA>`. If someone else pushed to
  the branch in between, the lease fails.
- A branch git-stack never pushed is leased against its remote-tracking ref
  with `--force-if-includes`, so commits you fetched but did not bring in are
  not overwritten either.

A branch whose lease fails is not pushed: `submit` warns, still pushes the rest
of the stack, and exits non-zero naming it. Fetch, look at what is there, bring
it in if it belongs, and run `submit` again.

## Sync-mode

Each stack has a sync-mode: `local` (the default) leaves pull requests to you,
and `github` will also keep the stack in step with a GitHub stack of pull
requests.

```sh
git stack mode            # -> local
git stack mode github     # -> stack rooted at feature-a is now github
git config stack.defaultSync github   # the default for stacks with no mode set
```

The mode is recorded on every branch of the stack (`branch.<name>.stackSync`),
and `create` copies it to the new branch, so deleting a merged bottom branch
keeps the rest in the same mode. `tree` tags the root of a github stack with
`[github]`.

A github stack must be linear, as GitHub's are: `mode github` refuses a stack
that forks, and `create`, `track` and `parent` refuse to fork one. It also
needs a remote to push to and the [GitHub CLI](https://cli.github.com) (`gh`).
`mode local` changes only the local mode. `mode github` also turns on
[`stack.trunkUpstream`](#restacking-onto-the-trunks-upstream) when it is unset,
so the stack follows `origin/main` rather than a local `main` nobody pulled.

### github mode

In a github stack, `git stack submit` also keeps the stack's pull requests on
GitHub, through `gh api`:

1. It pushes the branches first, as in local mode. Nothing on GitHub is touched
   unless every push succeeded.
2. For each branch, bottom first, it finds the open pull request whose head is
   that branch. If there is none, it opens one onto the branch below — the
   trunk for the bottom one. The title and body follow `gh pr create --fill`:
   with one commit, its subject and body; with several, the branch name and
   the list of their subjects. A pull request based elsewhere is retargeted.
3. It creates a GitHub stack of those pull requests, or extends the one the
   bottom pull request is already in.

```sh
git stack mode github
git stack submit
# pushed feature-a to origin (new branch)
# pushed feature-b to origin (new branch)
# opened #12 for feature-a onto main
# opened #13 for feature-b onto feature-a
# created GitHub stack #14: #12, #13
```

Switching a stack to github collects the pull requests it already has, from
the bottom up, into a GitHub stack; `submit` opens the rest. If the GitHub
stack has been changed on github.com (a pull request added or removed),
`submit` warns and leaves it alone rather than undoing the change. A branch
with no commits of its own stops `submit` before anything is pushed: GitHub
cannot open a pull request for it.

`git stack merge` asks GitHub to merge the current branch's pull request — and,
as GitHub merges a stack, every one below it — and returns at once. Every
branch up to the current one must be exactly what git-stack last pushed, and
its SHA goes with the request, so GitHub merges what was reviewed. The merge
runs on GitHub; `sync` takes in the result. In local mode `merge` refuses:
merge on your hosting service, then run `sync`.

In a github stack, `git stack sync` takes in what GitHub did instead of
restacking, since GitHub rebases the rest of the stack itself when its bottom
merges:

- a branch whose pull request merged is dropped from the stack, as `drop` would
  — its ref is kept, for you or your worktree tool to delete;
- every other branch is moved to its remote tip, where its worktree has it
  checked out if one does (`reset --keep`), and its base and pushed SHA are
  re-recorded there;
- a branch with commits that are not on the remote is left alone, with the
  branches above it, and `sync` exits non-zero naming them.

`restack` still replays a github stack when you ask for it; `submit` then
pushes the result. With `stack.trunkUpstream`, the stack follows the trunk as
GitHub sees it (`origin/main`), which is usually what a github stack wants.

## Worktrees

Stack metadata lives in git config, which every worktree of a repository
shares, so `tree`, `restack`, `sync` and `drop` see the same stacks from any of
them.

A branch that another worktree has checked out cannot be checked out here, so
`restack`, `sync` and `drop` rebase it from inside that worktree instead
(`git -C <worktree> rebase ...`). On a conflict the rebase there is aborted, and
the message says `cd <worktree>` rather than `git checkout <branch>`.

If that worktree has uncommitted changes to tracked files, a rebase or merge in
progress, or no longer exists on disk, the branch is skipped together with every
branch stacked on it, and the rest of the stack is still restacked. The command
then lists what it skipped and exits non-zero instead of printing `done.`. A
branch that is already up to date is never skipped.

Two worktrees restacking at once can collide on git's config lock. git-stack
retries a locked write for about a second; a lock that outlasts that was left
behind by a killed git, and git-stack tells you where it is rather than
removing it.

### Anchors

A worktree tool such as git-wt makes a branch for each worktree it creates.
That branch sits on the trunk with no commits of its own, and your stacks grow
on top of it. Register it as an **anchor** so git-stack knows what it is:

```sh
git stack anchor feature-x      # -> anchored feature-x; anchor(s): feature-x
git stack anchor                # (no args) -> anchor(s): feature-x
git stack unanchor feature-x    # -> unanchored feature-x; no anchor left
```

An anchor is not part of any stack. `git stack create` on an anchor records the
anchor's **trunk** as the new branch's parent, so the stack is restacked onto
the trunk, its first PR targets the trunk, and the anchor itself is never
rebased. What the anchor adds is membership: every branch created on it, or on
top of such a branch, records `branch.<name>.stackAnchor`. It is kept on every
branch rather than on the stack's root, because deleting a merged root deletes
its config with it.

`git stack tree` draws each anchor as a heading under its trunk, with the
stacks that belong to it one level further in:

```
  main (trunk)
    feature-x (anchor)
      feat-a (1 commit(s))
      * feat-b (1 commit(s))
      fix-c (2 commit(s))
    other-branch (1 commit(s))
```

It looks like a parent, but it is not one: `feat-a` and `fix-c` are restacked
onto `main`. The heading says ``(anchor, N behind; run `git stack sync`)`` when
the trunk has moved on, and `(anchor, done)` once every branch created on it
has been deleted — the worktree can then be removed with your worktree tool.
git-stack never deletes an anchor or a worktree. When your worktree tool deletes
the anchor branch, the next git-stack command unregisters it and says so; any
stacks still on it stay, as ordinary stacks on the trunk.

`git stack down` from a stack's root goes to its anchor rather than the trunk —
the trunk is usually checked out in another worktree, and the anchor is where
the next stack is created — and `git stack up` from an anchor goes to its stack,
or lists them when there are several.

#### `sync` in an anchor

Run from an anchor, or from a branch of a stack on one, `git stack sync` works
on that anchor only:

1. It restacks every stack on the anchor (not just the current one) onto the
   trunk — or the trunk's upstream, with `stack.trunkUpstream`.
2. It heals only the anchor's own orphans. Orphans elsewhere belong to other
   worktrees, where their stacks may be mid-edit; `sync` says how many it left
   alone, and `git stack sync --all` heals them too.
3. It fast-forwards the anchor to that same trunk ref, so the next stack
   created on it starts from there. An anchor checked out in a worktree is
   merged there (`git -C <worktree> merge --ff-only`); one that is not checked
   out is moved with `git update-ref`. An anchor with commits of its own, or
   whose worktree has uncommitted changes or an operation in progress, is left
   where it is with a warning.

Run anywhere else, `sync` behaves as it always has and heals every orphan in
the repository.

A branch that stacks already grew on can be anchored too, as long as it sits on
a trunk with no commits of its own. Its stacks move onto the trunk and join the
anchor; only the metadata changes, and the next `sync` does the rebasing. A
branch that does have commits of its own is refused.

A trunk cannot be an anchor, and an anchor cannot be a parent (`track` and
`parent` refuse it). `unanchor` keeps the stacks; they become ordinary stacks on the
trunk.

## Development

The suite lives in `test/`, split by topic (`init_test.rb`, `sync_test.rb`,
`drop_test.rb`, …), with the shared harness in `test/support/helper.rb`. Each
file is a Spinel **snapshot test**: it drives its commands in throwaway
repositories and prints a transcript of exactly what they emit (output + exit
status). `spin test` compiles each one with Spinel and diffs its transcript
against the committed snapshot beside it — any change in behaviour shows up as
a diff.

```sh
spin test                 # run the test and diff its output against the snapshot
spin test --regen         # refresh the snapshot after an intentional change
```

It is also a plain Ruby program, so you can print/regenerate the transcript
under CRuby without Spinel:

```sh
ruby test/sync_test.rb                                 # print one file's transcript
ruby test/sync_test.rb > test/sync_test.rb.expected    # regenerate that snapshot
```

By default it drives the Ruby script under CRuby; point `GIT_STACK` at another
build to test that one instead:

```sh
GIT_STACK="$PWD/build/bin/git-stack" ruby test/sync_test.rb   # compiled Spinel binary
```

CI also runs RuboCop. `.rubocop.yml` turns off the rules that break under Spinel
or do not suit this code. A rule new to RuboCop may be another such, so review
what `-a` changes before keeping it:

```sh
bundle install
bundle exec rubocop
```

## License

MIT — see [LICENSE](LICENSE).
