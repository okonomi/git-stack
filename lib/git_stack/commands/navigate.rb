# frozen_string_literal: true

module GitStack
  def self.cmd_parent(args)
    branch = current_branch
    new_parent = arg0(args)
    trunks = trunk_branches
    if new_parent.empty?
      puts effective_parent(branch, trunks)
      # Only the read path looks for a note; setting a parent has none to print.
      print_parent_note(branch, trunks)
      return
    end
    die("cannot set parent of trunk '#{branch}'") if is_trunk?(branch, trunks)
    refuse_anchor_parent!(new_parent)
    topology = StackRepository.load_topology(trunks)
    refuse_github_fork!(topology, new_parent, branch)
    topology.validate_new_parent!(branch, new_parent, "setting it as parent")
    reparent!(branch, new_parent, "failed to set parent of '#{branch}'")
    info "parent of '#{branch}' set to '#{new_parent}'"
  end

  def self.cmd_track(args)
    branch = current_branch
    trunks = trunk_branches
    parent = arg0(args)
    die("cannot track trunk '#{branch}'") if is_trunk?(branch, trunks)
    # The trunk its history rests on, not just the primary.
    parent = containing_trunk(branch, trunks) if parent.empty?
    refuse_anchor_parent!(parent)
    topology = StackRepository.load_topology(trunks)
    refuse_github_fork!(topology, parent, branch)
    topology.validate_new_parent!(branch, parent, "tracking it")
    reparent!(branch, parent, "failed to track '#{branch}'")
    info "tracking '#{branch}' on top of '#{parent}'"
  end

  def self.cmd_untrack(_args)
    branch = current_branch
    untrack!(branch)
    info "'#{branch}' is no longer tracked in a stack"
  end

  def self.cmd_down(_args)
    branch = current_branch
    trunks = trunk_branches
    parent = effective_parent(branch, trunks)
    # A stack's root steps down to its anchor rather than the trunk: the trunk is
    # usually checked out in another worktree, and the anchor is where the next
    # stack is created.
    if parent != branch && is_trunk?(parent, trunks)
      anchor = get_anchor(branch)
      parent = anchor if !anchor.empty? && branch_ref_exists?(anchor) && configured_anchors.include?(anchor)
    end
    # Every trunk, and a branch hand-configured as its own parent.
    die("already at the bottom of the stack") if parent == branch
    die("parent branch '#{parent}' no longer exists") unless branch_ref_exists?(parent)
    # An untracked parent has no row in `tree`; say so before moving HEAD there
    # (#85).
    print_parent_note(branch, trunks)
    checkout!(parent)
  end

  def self.cmd_up(args)
    branch = current_branch
    trunks = trunk_branches
    want = arg0(args)
    # An anchor has no children in the graph; its stacks stand in for them.
    anchored = configured_anchors.include?(branch)

    unless want.empty?
      children = anchored ? anchor_stacks(StackRepository.load_topology(trunks), anchor_memberships, branch, trunks) : named_children_of(branch, trunks)
      # The menu path's wording: "'x' is not stacked..." would imply some other name
      # would have worked.
      die("no branch stacked on top of '#{branch}'") if children.empty?
      die("'#{want}' is not stacked directly on '#{branch}'") unless children.include?(want)
      checkout!(want)
      return
    end

    children = anchored ? anchor_stacks(StackRepository.load_topology(trunks), anchor_memberships, branch, trunks) : children_of(branch, trunks)
    die("no branch stacked on top of '#{branch}'") if children.empty?

    if children.length == 1
      checkout!(children[0])
      return
    end

    info "'#{branch}' has multiple #{anchored ? "stacks" : "children"}; pick one:"
    children.each do |child|
      info "  #{PROG} up #{child}"
    end
    exit 1
  end
end
