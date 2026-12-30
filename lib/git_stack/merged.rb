# frozen_string_literal: true

module GitStack
  # --- merged branches --------------------------------------------------------

  # Where `branch`'s own commits begin, or "" when it has none.
  #
  # Counted from the recorded base. Without that, a branch just created on a parent
  # that then lands would be dropped before its first commit.
  def self.own_base(branch, ref)
    tip = branch_ref(branch)
    base = get_base(branch)
    base = git_out("merge-base #{tip} #{sh(ref)}") if base.empty? || !git_ok("merge-base --is-ancestor #{sh(base)} #{tip}")
    return "" if base.empty? || git_out("rev-list --count #{sh(base)}..#{tip}") == "0"

    base
  end

  # How much of `branch` its trunk, `ref`, already has, by a merge commit, a rebase
  # merge or a squash merge: "all" up to its tip, its "own" commits, or "" when
  # neither, or when it has none. Asked of git alone, so it needs no host and no `gh`.
  def self.landed_part(branch, ref)
    behind, ahead = ahead_behind(ref, branch)
    return "" if behind == 0

    base = own_base(branch, ref)
    return "" if base.empty?

    tip = branch_ref(branch)
    if ahead == 0
      # A standby branch moved up to its trunk by hand looks the same, its base being
      # older. A merge commit leaves the branch off the trunk's own line; moving up
      # puts it on that line.
      line = unpack_lines(git_out("rev-list --first-parent #{sh(base)}..#{sh(ref)}"))
      return line.include?(git_out("rev-parse #{tip}")) ? "" : "all"
    end
    # Commits that cancel out, or change nothing, would pass both tests below.
    return "" if git_ok("diff --quiet #{sh(base)} #{tip}")

    # Squash merge: merging the branch again would change nothing. Lost once the
    # trunk edits the same lines, which is what the patch-ids below survive.
    merged = unpack_lines(git_out("merge-tree --write-tree #{sh(ref)} #{tip}"))
    return "all" if !merged.empty? && merged[0] == git_out("rev-parse #{sh("#{ref}^{tree}")}")

    # `git cherry` passes over merge commits, so it cannot vouch for a range with one.
    return "" unless git_out("rev-list --merges --count #{sh(base)}..#{tip}") == "0"

    own = unpack_lines(git_out("cherry #{sh(ref)} #{tip} #{sh(base)}"))
    !own.empty? && own.all? { |line| line.start_with?("- ") } ? "own" : ""
  end

  # The branches in `roots`' subtrees that have landed, as the keys of a Hash.
  #
  # A branch whose child was squash-merged after it, over the same lines, fails
  # every test of its own: the trunk no longer reads as it left it. So one that has
  # landed whole vouches for the stack branches under it that its history contains.
  def self.landed_branches(roots, trunks, topology, onto)
    landed = {}
    roots.each do |root|
      topology.order_branches(root).each do |branch|
        next if is_trunk?(branch, trunks) || !topology.branch?(branch)

        ref = parent_ref(landing_trunk(branch, trunks, topology), onto)
        part = landed_part(branch, ref)
        next if part.empty?

        landed[branch] = part
        next unless part == "all"

        below = topology.parent_of(branch)
        seen = {}
        while topology.tracked?(below) && topology.branch?(below) && !is_trunk?(below, trunks) && !seen.key?(below)
          seen[below] = true
          # In the trunk already, it is a standby branch, not one that landed.
          if ahead_behind(ref, below)[1] > 0 && !own_base(below, ref).empty? &&
             git_ok("merge-base --is-ancestor #{branch_ref(below)} #{branch_ref(branch)}")
            landed[below] = part
          end
          below = topology.parent_of(below)
        end
      end
    end
    landed
  end

  # The trunk `branch`'s stack lands in: the one recorded at its bottom, else the
  # one its history rests on.
  def self.landing_trunk(branch, trunks, topology)
    bottom = topology.parent_of(topology.stack_root(branch))
    is_trunk?(bottom, trunks) ? bottom : containing_trunk(branch, trunks)
  end

  # Give `child` a new parent because its old one, `merged`, has landed. The base
  # stays: it marks where the child's own commits begin, and moving it to the
  # merge-base would replay the landed ones.
  def self.reparent_past!(child, merged, parent)
    die("failed to reparent '#{child}' onto '#{parent}'") unless set_parent(child, parent)
    record_tip_base(child, "refs/heads/#{merged}") if get_base(child).empty?
    nil
  end

  # Drop every merged branch in `roots`' subtrees from the stack, giving its
  # children to the nearest parent that stays. Config only: the refs are kept.
  # Returns branch -> where its worktree can go if it is deleted.
  def self.drop_merged!(roots, trunks, topology, onto)
    landed = landed_branches(roots, trunks, topology, onto)
    homes = {}
    # Built apart from `homes`, which prefers the anchor.
    above = {}
    roots.each do |root|
      topology.order_branches(root).each do |branch|
        next if !landed.key?(branch) || above.key?(branch)

        trunk = landing_trunk(branch, trunks, topology)
        parent = topology.parent_missing?(branch) ? trunk : topology.parent_of(branch)
        parent = trunk if parent.empty?
        parent = above[parent] if above.key?(parent)
        topology.children_of(branch).each { |child| reparent_past!(child, branch, parent) }
        anchor = get_anchor(branch)
        untrack!(branch)
        above[branch] = parent
        homes[branch] = anchor.empty? ? parent : anchor
        info "'#{branch}': already in '#{ref_label(parent_ref(trunk, onto))}'; dropped it from the stack"
      end
    end
    homes
  end

  # The roots of what is left of `roots`' subtrees in `before` once `gone` are
  # dropped: each branch whose parent in `after` is not in there with it.
  def self.surviving_roots(roots, before, after, gone)
    left = {}
    roots.each do |root|
      before.order_branches(root).each { |branch| left[branch] = true unless gone.key?(branch) }
    end
    left.keys.reject { |branch| left.key?(after.parent_of(branch)) }
  end

  # Delete the refs of the `homes` branches, or with `prune` off say how to.
  def self.prune_merged!(homes, prune, held)
    return nil if homes.empty?

    unless prune
      names = homes.keys.map { |branch| sh(branch) }.join(" ")
      info "the branches are kept; delete them with: git branch -D #{names}"
      return nil
    end

    homes.keys.each do |branch|
      wt = worktree_of(held, branch)
      unless wt.empty?
        info "warning: kept '#{branch}': worktree '#{wt}' has it checked out"
        next
      end
      err = current_branch_or_empty == branch ? git_error("checkout #{sh(homes[branch])}") : ""
      err = git_error("branch -D #{sh(branch)}") if err.empty?
      if err.empty?
        info "deleted branch #{green(branch)}"
      else
        info "warning: kept '#{branch}'. #{git_says(err)}"
      end
    end
    nil
  end

  # Point out branches that look finished but give git nothing to prove it by: no
  # commit the trunk lacks, and an upstream that is gone. Not dropped, since a
  # remote branch can be deleted for other reasons.
  def self.note_finished(roots, trunks, topology, onto)
    rows = unpack_lines(git_out("for-each-ref --format='%(refname)%09%(upstream:track)' refs/heads/"))
    gone = rows.select { |row| tab_field(row, 1) == "[gone]" }.map { |row| tab_field(row, 0).delete_prefix("refs/heads/") }
    return nil if gone.empty?

    roots.each do |root|
      topology.order_branches(root).each do |branch|
        next if !gone.include?(branch) || is_trunk?(branch, trunks)
        next unless ahead_behind(parent_ref(landing_trunk(branch, trunks, topology), onto), branch)[1] == 0

        info "note: '#{branch}' has no commits of its own and its upstream is gone; " \
             "if it is finished, run '#{PROG} drop #{branch} --delete'"
      end
    end
    nil
  end
end
