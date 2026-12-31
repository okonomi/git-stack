# frozen_string_literal: true

module GitStack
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

  # Give `child` a new parent because its old one, `merged`, has landed. The base
  # stays: it marks where the child's own commits begin, and moving it to the
  # merge-base would replay the landed ones.
  def self.reparent_past!(child, merged, parent)
    die("failed to reparent '#{child}' onto '#{parent}'") unless set_parent(child, parent)
    record_tip_base(child, "refs/heads/#{merged}") if get_base(child).empty?
    nil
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
  def self.prune_merged!(homes, prune, worktrees)
    return nil if homes.empty?

    unless prune
      names = homes.keys.map { |branch| sh(branch) }.join(" ")
      info "the branches are kept; delete them with: git branch -D #{names}"
      return nil
    end

    homes.keys.each do |branch|
      wt = worktrees.holder_of(branch)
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
end
