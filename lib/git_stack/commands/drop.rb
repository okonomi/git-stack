# frozen_string_literal: true

module GitStack
  # Splice `branch` out: reconnect its children to its parent, untrack it, and
  # restack them -- for when the bottom of a stack has merged. Run while the branch
  # still exists, so children reconnect to the real grandparent; delete-then-`sync`
  # could only heal them onto trunk.
  #
  # Rewrites config only; `--delete` also removes the ref.
  def self.cmd_drop(args)
    delete = has_flag?(args, "--delete")
    operand = first_operand(args)
    # HEAD read once, for both the default branch and where to return.
    original = current_branch_or_empty
    branch = operand.empty? ? require_branch(original) : operand
    trunks = trunk_branches
    die("cannot drop trunk '#{branch}'") if is_trunk?(branch, trunks)

    # Stale after the rewrites below, which rebuild it.
    topology = StackRepository.load_topology(trunks)
    die("branch '#{branch}' does not exist") unless topology.branch?(branch)

    # A missing parent cannot be the target: the restack below does not heal, so
    # writing that name onto each child would turn one orphan into N. The trunk is
    # resolved only when needed, since `containing_trunk` costs a `rev-list` per
    # trunk.
    parent = topology.parent_of(branch)
    trunk = topology.reconnect_needs_trunk?(branch) ? containing_trunk(branch, trunks) : ""
    # Only a missing parent has a dead name to report.
    if topology.parent_missing?(branch)
      info "'#{branch}': parent '#{parent}' no longer exists; reconnecting children onto trunk '#{trunk}'"
    end
    parent = topology.reconnect_target(branch, trunk)

    moved = topology.children_of(branch)
    worktrees = Worktrees.load(original)
    trunk_refs = TrunkRefs.load(trunks)
    StackRestacker.new(trunks, topology, worktrees, trunk_refs, original, false, "drop").refuse_uncommitted!(moved, parent)
    # Merged, its commits are the trunk's now; unmerged, they pass to the children.
    merged = !moved.empty? && MergedBranches.new(trunks, topology, trunk_refs).landed([branch]).key?(branch)
    moved.each do |child|
      if merged
        reparent_past!(child, branch, parent)
      else
        reparent!(child, parent, "failed to reparent '#{child}' onto '#{parent}'")
      end
    end

    untrack!(branch)
    info "dropped #{green(branch)}; reparented children onto #{cyan(parent)}"

    topology = StackRepository.load_topology(trunks)
    # "restack", not "drop", on conflict: the splice is already in config.
    restacker = StackRestacker.new(trunks, topology, worktrees, trunk_refs, original, false, "restack")
    skipped = ""
    moved.each do |child|
      skipped = "#{skipped}#{restacker.restack(child)}"
    end

    if delete
      # The checked-out branch cannot be deleted.
      git_ok("checkout #{sh(parent)}") if current_branch_or_empty == branch
      # Bare: `branch -D` only sees branches (see `branch_ref`).
      err = git_error("branch -D #{sh(branch)}")
      die("dropped '#{branch}' but failed to delete its ref. #{git_says(err)}") unless err.empty?
      info "deleted branch #{green(branch)}"
    end

    # The restack may have left HEAD on a moved child, and `--delete` may have
    # removed `original`.
    if !original.empty? && original != current_branch_or_empty && branch_ref_exists?(original)
      git_ok("checkout #{sh(original)}")
    end
    # Last, so the splice, the delete and the return to `original` still happen.
    report_skipped!(skipped, "restack")
    nil
  end
end
