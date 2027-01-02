# frozen_string_literal: true

module GitStack
  module Stack
    # Parents that were deleted without all of their commits being in the trunk. The
    # orphan above one may be the last branch to have them.
    class DeletedParents
      def initialize(workspace)
        @topology = workspace.topology
        @trunk_refs = workspace.trunk_refs
      end

      # Give such commits to the orphans in `roots`' subtrees, by lowering their base.
      # Before asking what has merged: an orphan whose own commits have would leave the
      # stack, and its parent's with it.
      def keep_commits!(roots)
        roots.each do |root|
          @topology.order_branches(root).each do |branch|
            keep!(branch) if @topology.branch?(branch) && @topology.parent_missing?(branch)
          end
        end
        nil
      end

      private

      def keep!(branch)
        orphan = Branch.new(branch)
        base = orphan.base_now
        return if base.empty? || !Git::Commits.ancestor?(base, Git::Branches.ref(branch))

        trunk = @topology.trunks.containing(branch)
        ref = @trunk_refs.ref_of(trunk)
        landed = Git::LandedHistory.newest(base, ref)
        landed = Git::Commits.merge_base(base, ref) if landed.empty?
        return if landed == base || landed.empty?

        Output.info "'#{branch}': its deleted parent '#{@topology.parent_of(branch)}' has commits that '#{trunk}' does not; keeping them"
        orphan.set_base(landed)
        nil
      end
    end
  end
end
