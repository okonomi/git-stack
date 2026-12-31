# frozen_string_literal: true

module GitStack
  module Commands
    # Rebase the stack the current branch is in onto its parents. Only that one:
    # anything more would rebase branches the user never named.
    #
    # It has never touched the network, so unlike `sync` it does not fetch.
    class Restack < Command
      def run
        original = GitStack.current_branch
        trunks = GitStack.trunk_branches
        topology = StackRepository.load_topology(trunks)
        root = topology.stack_root(original)
        worktrees = Worktrees.load(original)
        trunk_refs = TrunkRefs.load(trunks)
        restacker = StackRestacker.new(trunks, topology, worktrees, trunk_refs, original, false, "restack")
        restacker.refuse_uncommitted!([root], "")

        # A github stack is replayed too: asked for by name, it is the user's call, and
        # `submit` then pushes the result.
        info "restacking stack rooted at #{cyan(root)}"
        skipped = restacker.restack(root)

        GitStack.return_home!(original, "restack")
        GitStack.report_skipped!(skipped, "restack")
        info green("done.")
        nil
      end
    end
  end
end
