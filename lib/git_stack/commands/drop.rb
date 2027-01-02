# frozen_string_literal: true

module GitStack
  module Commands
    # Splice a branch out: reconnect its children to its parent, untrack it, and restack
    # them. Run while the branch still exists, so the children find the real
    # grandparent; delete-then-`sync` could only heal them onto trunk.
    class Drop < Command
      def initialize(args)
        super
        @delete = Operands.flag?(args, "--delete")
        @operand = Operands.first_operand(args)
        # The branch to drop and where the command started; `run` fills these in.
        @branch = ""
        @original = ""
      end

      def max_operands = 1
      def accepts?(flag) = flag == "--delete"

      def run
        # HEAD read once, for both the default branch and where to return.
        @original = Git::Head.branch_or_empty
        @branch = @operand.empty? ? Git::Head.require_branch(@original) : @operand
        trunks = Stack::Trunks.load
        raise Error, "cannot drop trunk '#{@branch}'" if trunks.member?(@branch)
        if Stack::Anchors.registered?(@branch)
          raise Error, "cannot drop anchor '#{@branch}'; '#{PROG} unanchor #{@branch}' unregisters it"
        end

        topology = Stack::Topology.load(trunks)
        raise Error, "branch '#{@branch}' does not exist" unless topology.branch?(@branch)

        moved = topology.children_of(@branch)
        parent = new_parent(topology, moved)
        workspace = Stack::Workspace.load(topology, @original)
        Stack::Restacker.new(workspace, moved, heal_orphans: false, verb: "drop").refuse_uncommitted!(moved, parent)
        Stack::DeletedParents.new(workspace).keep_commits!([@branch]) unless moved.empty?
        # Merged, its commits are the trunk's now; unmerged, they pass to the children.
        merged = !moved.empty? && Stack::MergedBranches.new(workspace).landed([@branch]).key?(@branch)

        # Under a deleted parent the base is that one's tip, and its commits would go.
        start = topology.parent_missing?(@branch) ? "" : Stack::Branch.new(@branch).base
        splice_out!(moved, parent, start, merged)
        # Reloaded: the splice made the topology stale.
        skipped = restack(moved, workspace.reload(@original))
        delete_ref!(parent) if @delete
        return_to_original
        # Last, so the splice, the delete and the return to `@original` still happen.
        Stack::Restacker.refuse_skipped!(skipped, "restack")
        nil
      end

      private

      # A missing parent cannot be the target: the restack does not heal, so writing
      # that name onto each child would turn one orphan into N.
      def new_parent(topology, moved)
        trunk = topology.reconnect_needs_trunk?(@branch) ? topology.trunks.containing(@branch) : ""
        # Only a missing parent has a dead name to report.
        if !moved.empty? && topology.parent_missing?(@branch)
          info "'#{@branch}': parent '#{topology.parent_of(@branch)}' no longer exists; reconnecting children onto trunk '#{trunk}'"
        end
        topology.reconnect_target(@branch, trunk)
      end

      # `start` is where the commits of an unmerged branch begin.
      def splice_out!(moved, parent, start, merged)
        moved.each do |child|
          if merged
            Stack::Branch.new(child).reparent_past!(@branch, parent)
          else
            Stack::Branch.new(child).take_over!(start, parent)
          end
        end

        branch = Stack::Branch.new(@branch)
        in_stack = !moved.empty? || !branch.parent.empty?
        branch.untrack!
        unless in_stack
          info "'#{@branch}' is not in a stack"
          return
        end
        info "dropped #{green(@branch)}#{"; reparented children onto #{cyan(parent)}" unless moved.empty?}"
        nil
      end

      # Returns the skipped branches, as `Stack::Restacker#restack` does.
      def restack(moved, workspace)
        # "restack", not "drop", on conflict: the splice is already in config.
        restacker = Stack::Restacker.new(workspace, moved, heal_orphans: false, verb: "restack")
        skipped = []
        moved.each do |child|
          skipped.concat(restacker.restack(child))
        end
        skipped
      end

      def delete_ref!(parent)
        # The checked-out branch cannot be deleted.
        Git::Head.move_to(parent) if Git::Head.branch_or_empty == @branch
        err = Stack::Branch.new(@branch).delete_ref
        raise Error, "dropped '#{@branch}' but failed to delete its ref. #{Git.says(err)}" unless err.empty?

        info "deleted branch #{green(@branch)}"
        nil
      end

      # `--delete` may have removed `@original`, and `checkout` would then create it
      # again from a remote's branch of that name.
      def return_to_original
        return if @original.empty? || @original == Git::Head.branch_or_empty
        return unless Git::Branches.exist?(@original)

        Git::Head.move_to(@original)
        nil
      end
    end
  end
end
