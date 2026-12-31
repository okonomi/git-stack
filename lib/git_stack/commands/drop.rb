# frozen_string_literal: true

module GitStack
  module Commands
    # Splice a branch out: reconnect its children to its parent, untrack it, and
    # restack them -- for when the bottom of a stack has merged. Run while the branch
    # still exists, so children reconnect to the real grandparent; delete-then-`sync`
    # could only heal them onto trunk.
    #
    # Rewrites config only; `--delete` also removes the ref.
    class Drop < Command
      def initialize(args)
        @delete = GitStack.has_flag?(args, "--delete")
        @operand = GitStack.first_operand(args)
        # The branch to drop, where the command started, and the trunks; `run` fills
        # these in.
        @branch = ""
        @original = ""
        @trunks = [""]
        nil
      end

      def run
        # HEAD read once, for both the default branch and where to return.
        @original = GitStack.current_branch_or_empty
        @branch = @operand.empty? ? GitStack.require_branch(@original) : @operand
        @trunks = GitStack.trunk_branches
        die("cannot drop trunk '#{@branch}'") if GitStack.is_trunk?(@branch, @trunks)

        # Stale after the splice; `restack` loads its own.
        topology = StackRepository.load_topology(@trunks)
        die("branch '#{@branch}' does not exist") unless topology.branch?(@branch)

        parent = new_parent(topology)
        moved = topology.children_of(@branch)
        worktrees = Worktrees.load(@original)
        trunk_refs = TrunkRefs.load(@trunks)
        StackRestacker.new(@trunks, topology, worktrees, trunk_refs, @original, false, "drop").refuse_uncommitted!(moved, parent)
        # Merged, its commits are the trunk's now; unmerged, they pass to the children.
        merged = !moved.empty? && MergedBranches.new(@trunks, topology, trunk_refs).landed([@branch]).key?(@branch)

        splice_out!(moved, parent, merged)
        skipped = restack(moved, worktrees, trunk_refs)
        delete_ref!(parent) if @delete
        return_to_original
        # Last, so the splice, the delete and the return to `@original` still happen.
        GitStack.report_skipped!(skipped, "restack")
        nil
      end

      private

      # What the children go onto.
      #
      # A missing parent cannot be the target: the restack does not heal, so writing
      # that name onto each child would turn one orphan into N. The trunk is resolved
      # only when needed, since `containing_trunk` costs a `rev-list` per trunk.
      def new_parent(topology)
        trunk = topology.reconnect_needs_trunk?(@branch) ? GitStack.containing_trunk(@branch, @trunks) : ""
        # Only a missing parent has a dead name to report.
        if topology.parent_missing?(@branch)
          info "'#{@branch}': parent '#{topology.parent_of(@branch)}' no longer exists; reconnecting children onto trunk '#{trunk}'"
        end
        topology.reconnect_target(@branch, trunk)
      end

      def splice_out!(moved, parent, merged)
        moved.each do |child|
          if merged
            GitStack.reparent_past!(child, @branch, parent)
          else
            GitStack.reparent!(child, parent, "failed to reparent '#{child}' onto '#{parent}'")
          end
        end

        GitStack.untrack!(@branch)
        info "dropped #{green(@branch)}; reparented children onto #{cyan(parent)}"
        nil
      end

      # Returns the skipped branches, one per line, as `StackRestacker#restack` does.
      def restack(moved, worktrees, trunk_refs)
        topology = StackRepository.load_topology(@trunks)
        # "restack", not "drop", on conflict: the splice is already in config.
        restacker = StackRestacker.new(@trunks, topology, worktrees, trunk_refs, @original, false, "restack")
        skipped = ""
        moved.each do |child|
          skipped = "#{skipped}#{restacker.restack(child)}"
        end
        skipped
      end

      def delete_ref!(parent)
        # The checked-out branch cannot be deleted.
        GitStack.git_ok("checkout #{GitStack.sh(parent)}") if GitStack.current_branch_or_empty == @branch
        # Bare: `branch -D` only sees branches (see `branch_ref`).
        err = GitStack.git_error("branch -D #{GitStack.sh(@branch)}")
        die("dropped '#{@branch}' but failed to delete its ref. #{GitStack.git_says(err)}") unless err.empty?
        info "deleted branch #{green(@branch)}"
        nil
      end

      # The restack may have left HEAD on a moved child. `--delete` may have removed
      # `@original`, and `checkout` would then create it again from a remote's branch
      # of that name.
      def return_to_original
        return nil if @original.empty? || @original == GitStack.current_branch_or_empty
        return nil unless GitStack.branch_ref_exists?(@original)

        GitStack.git_ok("checkout #{GitStack.sh(@original)}")
        nil
      end
    end
  end
end
