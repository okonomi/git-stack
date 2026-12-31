# frozen_string_literal: true

module GitStack
  module Commands
    # Track the current branch on top of the parent named, or of its trunk.
    class Track < Command
      def initialize(args)
        @named_parent = GitStack.arg0(args)
        nil
      end

      def run
        branch = GitStack.current_branch
        trunks = GitStack.trunk_branches
        die("cannot track trunk '#{branch}'") if GitStack.is_trunk?(branch, trunks)
        GitStack.refuse_anchor_child!(branch, "track")
        # The trunk its history rests on, not just the primary.
        parent = @named_parent.empty? ? GitStack.containing_trunk(branch, trunks) : @named_parent
        GitStack.refuse_anchor_parent!(parent)
        topology = StackRepository.load_topology(trunks)
        GitStack.refuse_github_fork!(topology, parent, branch)
        topology.validate_new_parent!(branch, parent, "tracking it")
        GitStack.reparent!(branch, parent, "failed to track '#{branch}'")
        info "tracking '#{branch}' on top of '#{parent}'"
        nil
      end
    end
  end
end
