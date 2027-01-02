# frozen_string_literal: true

# git-stack -- manage stacked branches with plain git.
#
# A "stack" is a chain of branches where each branch records a parent and the
# commit its parent sat at when the branch was stacked, in git config:
#
#     branch.<name>.stackParent = <parent-branch>
#     branch.<name>.stackBase   = <sha>
#
# stackBase exists because a plain `git rebase <parent>` cannot survive a parent
# that was squash-merged and deleted: its commits no longer match by patch-id, so
# git re-applies them and conflicts. `git rebase --onto <parent> <base>` skips
# everything below the recorded base.
#
# Trunks (main/master, and optionally others like git-flow's `develop`) are the
# multi-valued `stack.trunk` key, auto-detected on first use.
#
# Written in the subset of Ruby that Spinel's AOT compiler accepts, so `spin
# build` turns it into a native binary; it also runs unchanged under CRuby. Many
# roundabout-looking shapes in lib/git_stack/ keep Spinel's inferred types concrete
# -- the emitted-RBS golden in CI holds that line.
#
# git/ wraps git and knows nothing of stacks, stack/ is what a stack is and what is
# done to one, and commands/ has a class for each command.
#
# Every function belongs to a class, and none sits directly under GitStack, so that a
# call says whose it is. test/names_test.rb checks that.

# Ships with Spinel too, spliced into the program at compile time.
require "optparse"

require_relative "git_stack/version"
require_relative "git_stack/color"
require_relative "git_stack/output"
require_relative "git_stack/error"
require_relative "git_stack/rows"
require_relative "git_stack/operands"
require_relative "git_stack/git"
require_relative "git_stack/git/config"
require_relative "git_stack/git/config_snapshot"
require_relative "git_stack/git/head"
require_relative "git_stack/git/commits"
require_relative "git_stack/git/branches"
require_relative "git_stack/git/renames"
require_relative "git_stack/git/remotes"
require_relative "git_stack/git/upstreams"
require_relative "git_stack/git/fetches"
require_relative "git_stack/git/push"
require_relative "git_stack/git/worktree"
require_relative "git_stack/git/worktrees"
require_relative "git_stack/git/distance"
require_relative "git_stack/git/distances"
require_relative "git_stack/git/rev"
require_relative "git_stack/git/rebase"
require_relative "git_stack/git/rebase_check"
require_relative "git_stack/git/merge_check"
require_relative "git_stack/git/landed_history"
require_relative "git_stack/github"
require_relative "git_stack/github/pull_request"
require_relative "git_stack/github/stack_contents"
require_relative "git_stack/github/intake"
require_relative "git_stack/github/lineup"
require_relative "git_stack/stack/settings"
require_relative "git_stack/stack/trunks"
require_relative "git_stack/stack/trunk_refs"
require_relative "git_stack/stack/anchors"
require_relative "git_stack/stack/anchor_memberships"
require_relative "git_stack/stack/push"
require_relative "git_stack/stack/branch"
require_relative "git_stack/stack/members"
require_relative "git_stack/stack/parent_note"
require_relative "git_stack/stack/topology"
require_relative "git_stack/stack/placement"
require_relative "git_stack/stack/renamed_parents"
require_relative "git_stack/stack/snapshot"
require_relative "git_stack/stack/workspace"
require_relative "git_stack/stack/merged_branches"
require_relative "git_stack/stack/deleted_parents"
require_relative "git_stack/stack/restacker"
require_relative "git_stack/stack/scope"
require_relative "git_stack/commands/command"
require_relative "git_stack/commands/init"
require_relative "git_stack/commands/plant"
require_relative "git_stack/commands/fell"
require_relative "git_stack/commands/anchor"
require_relative "git_stack/commands/unanchor"
require_relative "git_stack/commands/create"
require_relative "git_stack/commands/mode"
require_relative "git_stack/commands/up"
require_relative "git_stack/commands/down"
require_relative "git_stack/commands/parent"
require_relative "git_stack/commands/tree"
require_relative "git_stack/commands/track"
require_relative "git_stack/commands/untrack"
require_relative "git_stack/commands/restack"
require_relative "git_stack/commands/sync"
require_relative "git_stack/commands/drop"
require_relative "git_stack/commands/submit"
require_relative "git_stack/commands/merge"
require_relative "git_stack/commands/version"
require_relative "git_stack/commands/help"
require_relative "git_stack/cli"
