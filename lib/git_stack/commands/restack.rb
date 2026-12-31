# frozen_string_literal: true

module GitStack
  module Commands
    # Rebase the stack the current branch is in onto its parents. Only that one:
    # anything more would rebase branches the user never named.
    #
    # It has never touched the network, so unlike `sync` it does not fetch.
    class Restack < Command
      def run
        original = Git::Head.branch
        topology = Stack::Repository.load_topology(Stack::Trunks.load)
        root = topology.stack_root(original)
        workspace = Stack::Workspace.new(topology, Git::Worktrees.load(original), Stack::TrunkRefs.load(topology.trunks), original)
        restacker = Stack::Restacker.new(workspace, heal_orphans: false, verb: "restack")
        restacker.refuse_uncommitted!([root], "")

        # A github stack is replayed too: asked for by name, it is the user's call, and
        # `submit` then pushes the result.
        info "restacking stack rooted at #{cyan(root)}"
        skipped = restacker.restack(root)

        Git::Head.return_to!(original, "restack")
        Stack::Restacker.report_skipped!(skipped, "restack")
        info green("done.")
        nil
      end
    end
  end
end
