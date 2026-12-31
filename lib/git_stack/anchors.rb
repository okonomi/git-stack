# frozen_string_literal: true

module GitStack
  # An anchor is the branch a worktree tool makes for a worktree: it sits on a
  # trunk and carries no commits, and stacks grow on top of it. It is never a node
  # of the graph -- a stack created on it records the trunk as parent -- so it is
  # never restacked and never a PR base.
  #
  # `stackAnchor` goes on every branch of the stack, not only the root: deleting a
  # branch deletes its whole `branch.<name>` config section, and the root is the
  # branch deleted first, once it merges.

  # Every registered anchor, in config order. Shaped like `configured_trunks`.
  def self.configured_anchors
    out = Git.out("config --get-all stack.anchor")
    out.split("\n").map { |line| line.strip }.reject { |name| name.empty? }.uniq
  end

  def self.set_anchors(anchors)
    # Fails when the key is absent, which is fine.
    Git.config_write("--unset-all stack.anchor")
    anchors.each do |anchor|
      Git.config_write("--add stack.anchor #{Git.sh(anchor)}")
    end
  end

  # The anchor `branch`'s stack belongs to, or "".
  def self.get_anchor(branch)
    Git.out("config --get branch.#{Git.sh(branch)}.stackAnchor")
  end

  def self.set_anchor(branch, anchor)
    Git.config_write("branch.#{Git.sh(branch)}.stackAnchor #{Git.sh(anchor)}")
  end

  # Kept on the anchor itself, so it tells "every stack here was deleted" from
  # "no stack yet", and goes with the anchor when that is deleted.
  def self.mark_anchor_used(anchor)
    Git.config_write("branch.#{Git.sh(anchor)}.stackAnchorUsed true")
  end

  # Unset `stackAnchor` on every branch that names `anchor`, for when the anchor
  # stops being one. Its stacks stay, as ordinary stacks on the trunk.
  def self.release_anchor(anchor)
    AnchorMemberships.load.branches_on(anchor).each do |name|
      Git.config_write("--unset branch.#{Git.sh(name)}.stackAnchor")
    end
    nil
  end

  # Unregister every anchor whose branch is gone and release its stacks, saying
  # so. Checked on every command, as `Trunks.load` checks the trunks: the
  # worktree tool deletes the anchor without telling git-stack, and a stack left
  # naming it would be scoped and drawn under nothing.
  def self.prune_vanished_anchors
    anchors = configured_anchors
    return nil if anchors.empty?

    live = anchors.select { |anchor| Branches.exist?(anchor) }
    return nil if live.length == anchors.length

    set_anchors(live)
    anchors.reject { |anchor| live.include?(anchor) }.each do |gone|
      release_anchor(gone)
      Output.info "anchor '#{gone}' no longer exists; unregistered it (its stacks stay on the trunk)"
    end
    nil
  end

  # The registered anchors whose branch still exists.
  def self.live_anchors
    configured_anchors.select { |anchor| Branches.exist?(anchor) }
  end

  # True once a stack was created on `anchor` (see `mark_anchor_used`).
  def self.anchor_used?(anchor)
    Git.out("config --type=bool --get branch.#{Git.sh(anchor)}.stackAnchorUsed") == "true"
  end

  # Dies unless `candidate` may become a parent. An anchor is not a graph node.
  def self.refuse_anchor_parent!(candidate)
    return nil unless configured_anchors.include?(candidate)

    Output.die("'#{candidate}' is an anchor, not a stack branch; check it out and run '#{PROG} create <name>' on it instead")
    nil
  end

  # Dies if `branch`, about to be given a parent, is an anchor: it would then be
  # listed twice, as an anchor and as a stack branch.
  def self.refuse_anchor_child!(branch, action)
    return nil unless configured_anchors.include?(branch)

    Output.die("cannot #{action} anchor '#{branch}'; to make it a stack branch, run '#{PROG} unanchor #{branch}' first")
    nil
  end
end
