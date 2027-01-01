# frozen_string_literal: true

module GitStack
  module Commands
    class Help < Command
      def needs_repo? = false

      def run
        puts <<~HELP
          #{bold(PROG)} -- manage stacked branches with plain git

          #{bold("USAGE")}
              #{PROG} <command> [args]

          #{bold("COMMANDS")}
              init [branch...]      Set (or auto-detect) the trunk branch(es).
              plant [branch...]     Add branch(es) to the trunks, keeping the rest. (no args: list them)
              fell [branch...]      Remove branch(es) from the trunks; the branch itself is kept. (no args: list them)
              anchor [branch...]    Register branch(es) a worktree tool made as anchors to stack on. (no args: list them)
              unanchor [branch...]  Unregister anchor(s); their stacks stay on the trunk.
              create <name> [parent]
                                    Create <name> stacked on [parent] (or the current branch). (aliases: b, branch)
              tree                  Show the stack as a tree. (aliases: ls, list)
              up [child]            Check out the branch stacked on the current one. (alias: next)
              down                  Check out the current branch's parent. (alias: prev)
              parent [branch]       Show or set the parent of the current branch.
              track [parent]        Track the current branch on top of [parent] (or trunk).
              untrack               Stop tracking the current branch in a stack.
              drop [branch]         Splice [branch] (or the current branch) out of the stack, reconnecting its children to its parent. (--delete also removes the branch)
              restack               Rebase the whole stack so each branch sits on its parent.
              sync [--all] [--prune]
                                    Drop branches already merged into the trunk, reparent branches whose parent was deleted, then restack. In an anchor: its stacks only, then fast-forward the anchor (--all: every orphan). (--prune also deletes the merged branches)
              mode [local|github]   Show or set the current stack's sync-mode (default: stack.defaultSync, else local).
              submit                Push every branch of the current stack, parents first, with --force-with-lease.
              merge                 Ask GitHub to merge the current branch's PR and those below it (github mode); sync takes in the result.
              version               Show the git-stack version and the Spinel build revision.
              help                  Show this help.

          #{bold("EXAMPLE")}
              git checkout main
              #{PROG} create feature-a      # main -> feature-a
              #{PROG} create feature-b      # feature-a -> feature-b
              #{PROG} tree                  # inspect the stack
              # ... amend feature-a ...
              #{PROG} restack               # replay feature-b on the new feature-a

          #{bold("ENVIRONMENT")}
              GIT_STACK_DEBUG       When set, print each git and gh command to stderr before running it.
              NO_COLOR              When set, print without colors.

          Stack metadata is stored in git config: branch.<name>.stackParent (the
          parent branch) and branch.<name>.stackBase (the commit the branch's own
          work begins at, so restack can `git rebase --onto <parent> <base>` and
          survive a parent that was squash-merged and deleted).
        HELP
        nil
      end
    end
  end
end
