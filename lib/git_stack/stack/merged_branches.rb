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
        @trees = {}
      end

      # The branches in `roots`' subtrees that have landed, as the keys of a Hash.
      #
      # A branch whose child was squash-merged after it, over the same lines, fails
      # every test of its own. So one that has landed whole vouches for the stack
      # branches under it that its history contains.
      def landed(roots)
        merged = {}
        refs = landing_refs(roots)
        counts = Git::AheadBehind.batch(refs.keys, refs)
        refs.each do |branch, ref|
          part = landed_part(branch, ref, Git::AheadBehind.within(counts, ref, branch))
          next if part.empty?

          merged[branch] = part
          next unless part == "all"

          below = @topology.parent_of(branch)
          seen = {}
          while @topology.tracked?(below) && @topology.branch?(below) && !@topology.trunk?(below) && !seen.key?(below)
            seen[below] = true
            # In the trunk already, it is a standby branch, not one that landed.
            if !merged.key?(below) && Git::AheadBehind.of(ref, below)[1] > 0 && !own_base(below, ref).empty? &&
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
            @topology.children_of(branch).each { |child| Config.reparent_past!(child, branch, parent) }
            anchor = Config.anchor_of(branch)
            Config.untrack!(branch)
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

      # How much of `branch` its trunk, `ref`, already has, however it was merged: "all"
      # up to its tip, its "own" commits, or "".
      def landed_part(branch, ref, counts)
        behind, ahead = counts
        return "" if behind == 0

        base = own_base(branch, ref)
        return "" if base.empty?

        tip = Git::Branches.ref(branch)
        if ahead == 0
          # A standby branch moved up to its trunk by hand looks the same, its base being
          # older. A merge commit leaves the branch off the trunk's own line; moving up
          # puts it on that line.
          line = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(base)}..#{Git.sh(ref)}"))
          return line.include?(Git.out("rev-parse #{tip}")) ? "" : "all"
        end
        # Commits that cancel out, or change nothing, would pass both tests below.
        return "" if Git.ok?("diff --quiet #{Git.sh(base)} #{tip}")

        # Squash merge: merging the branch again would change nothing. Lost once the
        # trunk edits the same lines, which is what the patch-ids below survive.
        merged = Rows.unpack(Git.out("merge-tree --write-tree #{Git.sh(ref)} #{tip}"))
        return "all" if !merged.empty? && merged.first == tree_of(ref)

        # `git cherry` passes over merge commits, so it cannot vouch for a range with one.
        return "" unless Git.out("rev-list --merges --count #{Git.sh(base)}..#{tip}") == "0"

        own = Rows.unpack(Git.out("cherry #{Git.sh(ref)} #{tip} #{Git.sh(base)}"))
        !own.empty? && own.all? { it.start_with?("- ") } ? "own" : ""
      end

      # Asked once for each trunk, as every branch of a stack is compared with the same one.
      def tree_of(ref)
        @trees[ref] = Git.out("rev-parse #{Git.sh("#{ref}^{tree}")}") unless @trees.key?(ref)
        @trees[ref] || ""
      end

      # Where `branch`'s own commits begin, or "" when it has none.
      #
      # Counted from the recorded base. Without that, a branch just created on a parent
      # that then lands would be dropped before its first commit.
      def own_base(branch, ref)
        tip = Git::Branches.ref(branch)
        base = Config.base_of(branch)
        base = Git.out("merge-base #{tip} #{Git.sh(ref)}") if base.empty? || !Git.ancestor?(Git.sh(base), tip)
        return "" if base.empty? || Git.out("rev-list --count #{Git.sh(base)}..#{tip}") == "0"

        base
      end
    end
  end
end
