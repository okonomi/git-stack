# frozen_string_literal: true

module GitStack
  def self.get_parent(branch)
    Git.out("config --get branch.#{Git.sh(branch)}.stackParent")
  end

  def self.set_parent(branch, parent)
    Git.config_write("branch.#{Git.sh(branch)}.stackParent #{Git.sh(parent)}")
  end

  def self.clear_parent(branch)
    Git.config_write("--unset branch.#{Git.sh(branch)}.stackParent")
  end

  # The recorded stack base, or "" when none is (a branch predating stackBase, or
  # unrelated histories at reparent time).
  def self.get_base(branch)
    Git.out("config --get branch.#{Git.sh(branch)}.stackBase")
  end

  def self.set_base(branch, sha)
    Git.config_write("branch.#{Git.sh(branch)}.stackBase #{Git.sh(sha)}")
  end

  def self.clear_base(branch)
    Git.config_write("--unset branch.#{Git.sh(branch)}.stackBase")
  end

  # The base for reparenting an existing branch: the merge-base, not the parent's
  # tip, since the branch may already have diverged. With no common ancestor it is
  # left unset, and `restack` computes a merge-base itself.
  def self.record_reparent_base(branch, parent)
    base = Git.out("merge-base #{Branches.ref(branch)} #{Branches.ref(parent)}")
    if base.empty?
      Output.info "warning: no common ancestor of '#{branch}' and '#{parent}'; stack base not recorded"
      return
    end
    set_base(branch, base)
    nil
  end

  # The base for a branch sitting exactly on `onto`'s tip (after `create` or a
  # replay). `onto` is a full ref: the upstream a trunk child was replayed onto,
  # not the trunk it names as parent.
  def self.record_tip_base(branch, onto)
    set_base(branch, Git.out("rev-parse #{Git.sh(onto)}"))
    nil
  end

  # Set the parent and re-anchor the base together: a base left over from the old
  # parent replays the wrong range. `err` keeps each command's own wording.
  # `Restacker#restack` does not come through here; it anchors on the tip after
  # rebasing.
  #
  # Parent first, everywhere: config has no multi-key transaction, and a run cut
  # off between the two writes leaves a missing base, which `resolve_stack_base`
  # recovers as a merge-base. The other order would leave a base beside the old
  # parent.
  def self.reparent!(branch, parent, err)
    Output.die(err) unless set_parent(branch, parent)
    record_reparent_base(branch, parent)
    nil
  end

  # Parent, base, anchor and mode go together, so none outlives the stack it pointed into.
  def self.untrack!(branch)
    clear_parent(branch)
    clear_base(branch)
    # Fails when the key is absent, which is fine.
    Git.config_write("--unset branch.#{Git.sh(branch)}.stackAnchor")
    Git.config_write("--unset branch.#{Git.sh(branch)}.stackSync")
    nil
  end

  # Every `branch.<name>.stackParent` in one scan, so traversals read children in
  # memory rather than spawning `git` per node.
  def self.scan_stack_config
    Git.scan("config --get-regexp '^branch\\..*\\.stackparent$'", true)
  end

  # The parent `parent`/`down` answer with: a trunk is its own (the bottom), a
  # recorded parent wins, and otherwise the trunk the branch's history rests on.
  # The only place that resolves a trunk for a parentless branch; a snapshot cannot
  # afford `Trunks#containing` per node (#73).
  #
  # One hop only. "Where does this stack start" is `Topology#climb_to_root`'s
  # question (#80).
  def self.effective_parent(branch, trunks)
    return branch if trunks.member?(branch)

    parent = get_parent(branch)
    parent.empty? ? trunks.containing(branch) : parent
  end
end
