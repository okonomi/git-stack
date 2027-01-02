# frozen_string_literal: true

module GitStack
  module Commands
    class Down < Command
      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        parent = Stack::Branch.new(branch).effective_parent(trunks)
        on_trunk = trunks.member?(parent)
        # A stack's root steps down to its anchor: the trunk is usually checked out in
        # another worktree.
        parent = anchor_or(parent, branch) if parent != branch && on_trunk
        # Every trunk, and a branch hand-configured as its own parent.
        raise Error, "already at the bottom of the stack" if parent == branch
        # A trunk or an anchor was seen to exist when the command started.
        raise Error, "parent branch '#{parent}' no longer exists" unless on_trunk || Git::Branches.exist?(parent)

        # An untracked parent has no row in `tree`; say so before moving HEAD there
        # (#85).
        note = Stack::ParentNote.look_up(branch, trunks)
        info note unless note.empty?
        Git::Head.checkout!(parent)
        nil
      end

      private

      def anchor_or(parent, branch)
        anchor = Stack::Branch.new(branch).anchor
        Stack::Anchors.configured.include?(anchor) ? anchor : parent
      end
    end
  end
end
