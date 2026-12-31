# frozen_string_literal: true

module GitStack
  module Commands
    # Track the current branch on top of the parent named, or of its trunk.
    class Track < Command
      def max_operands = 1

      def initialize(args)
        @named_parent = Operands.arg0(args)
      end

      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        die("cannot track trunk '#{branch}'") if trunks.member?(branch)
        Stack::Anchors.refuse_child!(branch, "track")
        # The trunk its history rests on, not just the primary.
        parent = @named_parent.empty? ? trunks.containing(branch) : @named_parent
        Stack::Anchors.refuse_parent!(parent)
        topology = Stack::Repository.load_topology(trunks)
        Github.refuse_fork!(topology, parent, branch)
        topology.validate_new_parent!(branch, parent, "tracking it")
        Stack::Config.reparent!(branch, parent, "failed to track '#{branch}'")
        info "tracking '#{branch}' on top of '#{parent}'"
        nil
      end
    end
  end
end
