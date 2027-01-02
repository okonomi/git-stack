# frozen_string_literal: true

module GitStack
  module Commands
    # Only the stack the current branch is in, or those of the anchor it is: anything more
    # would rebase branches the user never named. Unlike `sync`, it never touches the
    # network.
    class Restack < Command
      def run
        original = Git::Head.branch
        topology = Stack::Repository.load_topology(Stack::Trunks.load)
        roots = roots_for(original, topology)
        workspace = Stack::Workspace.load(topology, original)
        restacker = Stack::Restacker.new(workspace, roots, heal_orphans: false, verb: "restack")
        restacker.refuse_uncommitted!(roots, "")

        # A github stack is replayed too: asked for by name, it is the user's call, and
        # `submit` then pushes the result.
        skipped = []
        roots.each do |root|
          info "restacking stack rooted at #{cyan(root)}"
          skipped.concat(restacker.restack(root))
        end

        Git::Head.return_to!(original, "restack")
        Stack::Restacker.report_skipped!(skipped, "restack")
        info green("done.")
        nil
      end

      private

      def roots_for(branch, topology)
        if Stack::Anchors.configured.include?(branch)
          roots = Stack::AnchorMemberships.load.stacks_on(branch, topology)
          raise Error, "no stack on anchor '#{branch}' to restack" if roots.empty?

          return roots
        end

        # An untracked branch can still be the parent of tracked ones.
        in_stack = topology.trunk?(branch) || topology.tracked?(branch) || !topology.children_of(branch).empty?
        raise Error, "'#{branch}' is not in a stack; check out a branch of the stack to restack" unless in_stack

        [topology.stack_root(branch)]
      end
    end
  end
end
