# frozen_string_literal: true

module GitStack
  module Stack
    # Which stack branches have landed in their trunk, and taking those out of the
    # stack.
    #
    # Answers for the topology of the workspace it was given: after a rewrite, reload
    # that and build a new one.
    class MergedBranches
      def initialize(workspace)
        @topology = workspace.topology
        @trunk_refs = workspace.trunk_refs
      end

      # The branches in `roots`' subtrees that have landed, as the keys of a Hash.
      #
      # A branch whose child was squash-merged after it, over the same lines, fails
      # every test of its own. So one that has landed whole vouches for the stack
      # branches under it that its history contains.
      def landed(roots)
        merged = {}
        refs = landing_refs(roots)
        check = Git::MergeCheck.new(refs, recorded_bases(refs.keys))
        refs.each do |branch, ref|
          part = check.part_of(branch)
          next if part.empty?

          merged[branch] = part
          next unless part == "all"

          below = @topology.parent_of(branch)
          seen = {}
          while @topology.tracked?(below) && @topology.branch?(below) && !@topology.trunk?(below) && !seen.key?(below)
            seen[below] = true
            # In the trunk already, it is a standby branch, not one that landed.
            if !merged.key?(below) && Git::AheadBehind.of(ref, below)[1] > 0 && !check.own_base(below, ref).empty? &&
               Git.ancestor?(Git::Branches.ref(below), Git::Branches.ref(branch))
              merged[below] = part
            end
            below = @topology.parent_of(below)
          end
        end
        merged
      end

      # Drop every merged branch in `roots`' subtrees from the stack, giving its
      # children to the nearest parent that stays. Config only: the refs are kept.
      # Returns branch -> where its worktree can go if it is deleted.
      def drop!(roots)
        merged = landed(roots)
        homes = {}
        # Built apart from `homes`, which prefers the anchor.
        above = {}
        roots.each do |root|
          @topology.order_branches(root).each do |branch|
            next if !merged.key?(branch) || above.key?(branch)

            trunk = landing_trunk(branch)
            parent = @topology.parent_missing?(branch) ? trunk : @topology.parent_of(branch)
            parent = trunk if parent.empty?
            parent = above[parent] if above.key?(parent)
            @topology.children_of(branch).each { |child| Branch.new(child).reparent_past!(branch, parent) }
            dropped = Branch.new(branch)
            anchor = dropped.anchor
            dropped.untrack!
            above[branch] = parent
            homes[branch] = anchor.empty? ? parent : anchor
            Output.info "'#{branch}': already in '#{Git::Branches.label(@trunk_refs.ref_of(trunk))}'; dropped it from the stack"
          end
        end
        homes
      end

      # Not dropped, since a remote branch can be deleted for other reasons.
      def note_finished(roots)
        rows = Rows.unpack(Git.out("for-each-ref --format='%(refname)%09%(upstream:track)' refs/heads/"))
        gone = rows.select { |row| Rows.field(row, 1) == "[gone]" }.map { |row| Rows.field(row, 0).delete_prefix("refs/heads/") }
        return if gone.empty?

        roots.each do |root|
          @topology.order_branches(root).each do |branch|
            next if !gone.include?(branch) || @topology.trunk?(branch)
            next unless Git::AheadBehind.of(@trunk_refs.ref_of(landing_trunk(branch)), branch)[1] == 0

            Output.info "note: '#{branch}' has no commits of its own and its upstream is gone; " \
                        "if it is finished, run '#{PROG} drop #{branch} --delete'"
          end
        end
        nil
      end

      private

      # The trunk `branch`'s stack lands in: the one recorded at its bottom, else the
      # one its history rests on.
      def landing_trunk(branch)
        bottom = @topology.parent_of(@topology.stack_root(branch))
        @topology.trunk?(bottom) ? bottom : @topology.trunks.containing(branch)
      end

      # branch -> the trunk ref it lands in, for every branch in `roots`' subtrees.
      def landing_refs(roots)
        refs = {}
        roots.each do |root|
          @topology.order_branches(root).each do |branch|
            next if @topology.trunk?(branch) || !@topology.branch?(branch)

            refs[branch] = @trunk_refs.ref_of(landing_trunk(branch))
          end
        end
        refs
      end

      # branch -> its recorded stack base, for those of `branches` that have one.
      def recorded_bases(branches)
        bases = {}
        branches.each do |branch|
          base = Branch.new(branch).base
          bases[branch] = base unless base.empty?
        end
        bases
      end
    end
  end
end
