# frozen_string_literal: true

module GitStack
  module Commands
    # Check out the current branch's parent.
    class Down < Command
      def run
        branch = GitStack.current_branch
        trunks = GitStack.trunk_branches
        parent = GitStack.effective_parent(branch, trunks)
        # A stack's root steps down to its anchor rather than the trunk: the trunk is
        # usually checked out in another worktree, and the anchor is where the next
        # stack is created.
        parent = anchor_or(parent, branch) if parent != branch && GitStack.is_trunk?(parent, trunks)
        # Every trunk, and a branch hand-configured as its own parent.
        die("already at the bottom of the stack") if parent == branch
        die("parent branch '#{parent}' no longer exists") unless GitStack.branch_ref_exists?(parent)
        # An untracked parent has no row in `tree`; say so before moving HEAD there
        # (#85).
        GitStack.print_parent_note(branch, trunks)
        GitStack.checkout!(parent)
        nil
      end

      private

      # The live anchor `branch`'s stack belongs to, or `parent` when it has none.
      def anchor_or(parent, branch)
        anchor = GitStack.get_anchor(branch)
        usable = !anchor.empty? && GitStack.branch_ref_exists?(anchor) && GitStack.configured_anchors.include?(anchor)
        usable ? anchor : parent
      end
    end
  end
end
