# frozen_string_literal: true

module GitStack
  # Which stack branches have landed in their trunk, and taking those out of the
  # stack. What makes one branch count as landed is in `landed_part`.
  #
  # Answers for the `topology` it was given: after a rewrite, load that again and
  # build a new one. `trunk_refs` is as in `StackRestacker`.
  class MergedBranches
    def initialize(trunks, topology, trunk_refs)
      @trunks = trunks
      @topology = topology
      @trunk_refs = trunk_refs
    end

    # The branches in `roots`' subtrees that have landed, as the keys of a Hash.
    #
    # A branch whose child was squash-merged after it, over the same lines, fails
    # every test of its own: the trunk no longer reads as it left it. So one that has
    # landed whole vouches for the stack branches under it that its history contains.
    def landed(roots)
      merged = {}
      roots.each do |root|
        @topology.order_branches(root).each do |branch|
          next if GitStack.is_trunk?(branch, @trunks) || !@topology.branch?(branch)

          ref = @trunk_refs.ref_of(landing_trunk(branch))
          part = GitStack.landed_part(branch, ref)
          next if part.empty?

          merged[branch] = part
          next unless part == "all"

          below = @topology.parent_of(branch)
          seen = {}
          while @topology.tracked?(below) && @topology.branch?(below) && !GitStack.is_trunk?(below, @trunks) && !seen.key?(below)
            seen[below] = true
            # In the trunk already, it is a standby branch, not one that landed.
            if GitStack.ahead_behind(ref, below)[1] > 0 && !GitStack.own_base(below, ref).empty? &&
               GitStack.git_ok("merge-base --is-ancestor #{GitStack.branch_ref(below)} #{GitStack.branch_ref(branch)}")
              merged[below] = part
            end
            below = @topology.parent_of(below)
          end
        end
      end
      merged
    end

    # The trunk `branch`'s stack lands in: the one recorded at its bottom, else the
    # one its history rests on.
    def landing_trunk(branch)
      bottom = @topology.parent_of(@topology.stack_root(branch))
      GitStack.is_trunk?(bottom, @trunks) ? bottom : GitStack.containing_trunk(branch, @trunks)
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
          @topology.children_of(branch).each { |child| GitStack.reparent_past!(child, branch, parent) }
          anchor = GitStack.get_anchor(branch)
          GitStack.untrack!(branch)
          above[branch] = parent
          homes[branch] = anchor.empty? ? parent : anchor
          GitStack.info "'#{branch}': already in '#{GitStack.ref_label(@trunk_refs.ref_of(trunk))}'; dropped it from the stack"
        end
      end
      homes
    end

    # Point out branches that look finished but give git nothing to prove it by: no
    # commit the trunk lacks, and an upstream that is gone. Not dropped, since a
    # remote branch can be deleted for other reasons.
    def note_finished(roots)
      rows = GitStack.unpack_lines(GitStack.git_out("for-each-ref --format='%(refname)%09%(upstream:track)' refs/heads/"))
      gone = rows.select { |row| GitStack.tab_field(row, 1) == "[gone]" }.map { |row| GitStack.tab_field(row, 0).delete_prefix("refs/heads/") }
      return nil if gone.empty?

      roots.each do |root|
        @topology.order_branches(root).each do |branch|
          next if !gone.include?(branch) || GitStack.is_trunk?(branch, @trunks)
          next unless GitStack.ahead_behind(@trunk_refs.ref_of(landing_trunk(branch)), branch)[1] == 0

          GitStack.info "note: '#{branch}' has no commits of its own and its upstream is gone; " \
                        "if it is finished, run '#{PROG} drop #{branch} --delete'"
        end
      end
      nil
    end
  end
end
