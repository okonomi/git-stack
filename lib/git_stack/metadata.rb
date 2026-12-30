# frozen_string_literal: true

module GitStack
  # --- stack metadata ---------------------------------------------------------

  def self.get_parent(branch)
    git_out("config --get branch.#{sh(branch)}.stackParent")
  end

  def self.set_parent(branch, parent)
    git_config_write("branch.#{sh(branch)}.stackParent #{sh(parent)}")
  end

  def self.clear_parent(branch)
    git_config_write("--unset branch.#{sh(branch)}.stackParent")
  end

  # The recorded stack base, or "" when none is (a branch predating stackBase, or
  # unrelated histories at reparent time).
  def self.get_base(branch)
    git_out("config --get branch.#{sh(branch)}.stackBase")
  end

  def self.set_base(branch, sha)
    git_config_write("branch.#{sh(branch)}.stackBase #{sh(sha)}")
  end

  def self.clear_base(branch)
    git_config_write("--unset branch.#{sh(branch)}.stackBase")
  end

  # The base for reparenting an existing branch: the merge-base, not the parent's
  # tip, since the branch may already have diverged. With no common ancestor it is
  # left unset, and `restack` computes a merge-base itself.
  def self.record_reparent_base(branch, parent)
    base = git_out("merge-base #{branch_ref(branch)} #{branch_ref(parent)}")
    if base.empty?
      info "warning: no common ancestor of '#{branch}' and '#{parent}'; stack base not recorded"
      return
    end
    set_base(branch, base)
    nil
  end

  # The base for a branch sitting exactly on `onto`'s tip (after `create` or a
  # replay). `onto` is a full ref: the upstream a trunk child was replayed onto,
  # not the trunk it names as parent.
  def self.record_tip_base(branch, onto)
    set_base(branch, git_out("rev-parse #{sh(onto)}"))
    nil
  end

  # Set the parent and re-anchor the base together: a base left over from the old
  # parent replays the wrong range. `err` keeps each command's own wording.
  # `restack_subtree` does not come through here; it anchors on the tip after
  # rebasing.
  #
  # Parent first, everywhere: config has no multi-key transaction, and a run cut
  # off between the two writes leaves a missing base, which `resolve_stack_base`
  # recovers as a merge-base. The other order would leave a base beside the old
  # parent.
  def self.reparent!(branch, parent, err)
    die(err) unless set_parent(branch, parent)
    record_reparent_base(branch, parent)
    nil
  end

  # Parent, base, anchor and mode go together, so none outlives the stack it pointed into.
  def self.untrack!(branch)
    clear_parent(branch)
    clear_base(branch)
    # Fails when the key is absent, which is fine.
    git_config_write("--unset branch.#{sh(branch)}.stackAnchor")
    git_config_write("--unset branch.#{sh(branch)}.stackSync")
    nil
  end

  # Every `branch.<name>.stackParent` in one scan, so traversals read children in
  # memory rather than spawning `git` per node.
  def self.scan_stack_config
    git_scan("config --get-regexp '^branch\\..*\\.stackparent$'", true)
  end

  def self.existing_branches
    Set.new(branch_names)
  end

  # Every local branch name. `%(refname)` stripped here, not `%(refname:short)`,
  # which answers `heads/<name>` when a tag shares the name.
  #
  # Also exposed as an Array for `stored_refname`, which has to search it:
  # `Set#find` is on Spinel's poly path and would widen every caller.
  def self.branch_names
    out = git_scan("for-each-ref --format='%(refname)' refs/heads/", false)
    unpack_lines(out).map { |name| name.delete_prefix("refs/heads/") }
  end

  # The branches `up`'s menu offers from `parent`: its recorded children, plus, for a
  # trunk, the detached roots `tree` draws under it -- stacks whose parent was
  # untracked or deleted (#85). Only the roots `containing_trunk` assigns to this
  # trunk, as `cmd_tree` places them, or `up` from `main` would check out a stack
  # built on `develop` (#91).
  #
  # Live roots only: a phantom would reach `checkout!` and fail in git's words, not
  # ours. `containing_trunk` runs last because it costs a `rev-list` per trunk.
  #
  # `select`/`concat` are safe here only because both receivers are inferred as
  # `Array[String]`. Off a concrete receiver they compile and pass
  # `spin test`, then die in the shipped binary; test/binary_test.sh drives this
  # path on the compiled artifact.
  def self.children_of(parent, trunks)
    topology = StackRepository.load_topology(trunks)
    children = topology.children_of(parent)
    return children unless is_trunk?(parent, trunks)

    ours = topology.live_detached_roots.select { |root| containing_trunk(root, trunks) == parent }
    children.concat(ours)
  end

  # What `up <name>` accepts from `parent`: the menu's list plus every other trunk's
  # detached roots. Naming a branch is not the silent jump the menu's
  # `containing_trunk` gate prevents, and refusing a row `tree` drew would bring
  # #85 back.
  def self.named_children_of(parent, trunks)
    topology = StackRepository.load_topology(trunks)
    children = topology.children_of(parent)
    return children unless is_trunk?(parent, trunks)

    children.concat(topology.live_detached_roots)
  end

  # The roots of the stacks created on `anchor`, sorted: what `up` offers from it,
  # and what `sync` takes in its scope. Live branches only, since `up` checks one
  # out. `members` is `anchor_memberships`.
  def self.anchor_stacks(topology, members, anchor, trunks)
    topology.tracked_branches.select do |name|
      members[name] == anchor && topology.branch?(name) && is_trunk?(topology.parent_of(name), trunks)
    end.sort
  end

  # The parent `parent`/`down` answer with: a trunk is its own (the bottom), a
  # recorded parent wins, and otherwise the trunk the branch's history rests on.
  # The only place that resolves a trunk for a parentless branch; a snapshot cannot
  # afford `containing_trunk` per node (#73).
  #
  # One hop only. "Where does this stack start" is `StackTopology#climb_to_root`'s
  # question (#80).
  def self.effective_parent(branch, trunks)
    return branch if is_trunk?(branch, trunks)

    parent = get_parent(branch)
    parent.empty? ? containing_trunk(branch, trunks) : parent
  end
end
