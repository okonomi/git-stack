# frozen_string_literal: true

module GitStack
  module Commands
    # Check out the current branch's parent.
    class Down < Command
      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        parent = Stack::Config.effective_parent(branch, trunks)
        # A stack's root steps down to its anchor rather than the trunk: the trunk is
        # usually checked out in another worktree, and the anchor is where the next
        # stack is created.
        parent = anchor_or(parent, branch) if parent != branch && trunks.member?(parent)
        # Every trunk, and a branch hand-configured as its own parent.
        die("already at the bottom of the stack") if parent == branch
        die("parent branch '#{parent}' no longer exists") unless Git::Branches.exist?(parent)
        # An untracked parent has no row in `tree`; say so before moving HEAD there
        # (#85).
        Stack::ParentNote.show(branch, trunks)
        Git::Head.checkout!(parent)
        nil
      end

      private

      # The live anchor `branch`'s stack belongs to, or `parent` when it has none.
      def anchor_or(parent, branch)
        anchor = Stack::Config.anchor_of(branch)
        usable = !anchor.empty? && Git::Branches.exist?(anchor) && Stack::Anchors.configured.include?(anchor)
        usable ? anchor : parent
      end
    end
  end
end
