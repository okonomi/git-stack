# frozen_string_literal: true

module GitStack
  # Register trunks alongside the existing ones. `init` needs the whole list
  # retyped, and a name left out silently unregisters that trunk.
  #
  # Reads `configured_trunks`, not `trunk_branches`, so it never auto-detects: that
  # dies in a repo with no main/master -- exactly where `plant my-base` is needed --
  # and elsewhere would plant `main` beside the name asked for.
  #
  # A planted branch keeps its `stackParent`. Every reader ignores a trunk's parent,
  # and keeping it makes `fell` an exact undo.
  def self.cmd_plant(args)
    return report_trunks if args.empty?

    refs = existing_branches
    trunks = configured_trunks
    args.each do |name|
      # Not shared with `cmd_init`'s loop: the per-name checks differ, and splitting
      # them would change which error `plant <a-trunk> <no-such-branch>` gets.
      die("branch '#{name}' does not exist") unless refs.include?(name)
      # Not a silent no-op: the list is a set, so planting again cannot be meant.
      die("'#{name}' is already a trunk") if is_trunk?(name, trunks)
    end
    check_trunk_repeats!(args)

    # Appended: config order is precedence, so the primary trunk stays first. Only
    # live names are carried over, or a dead one would look confirmed in the
    # summary. `live_trunks` re-asks existence rather than taking `refs`, which would
    # put a Set in a signature that is concrete today.
    planted = live_trunks(trunks) + args
    set_trunks(planted)
    info "planted #{green(args.join(", "))}; trunk(s): #{planted.join(", ")}"
    nil
  end

  # Unregister trunks, keeping the rest. Config only: the branch stays as an
  # untracked branch, and stacks on it are drawn as detached roots.
  #
  # Felling the last trunk is allowed and leaves the key unset, so the next command
  # auto-detects. That is how a wrong detection is undone without an `init` naming
  # the very branch you wanted gone.
  #
  # Reads `configured_trunks`, not the live list, so a dead name can still be
  # felled: when it is the last name and nothing is detectable, `trunk_branches`
  # dies before it can prune it.
  def self.cmd_fell(args)
    return report_trunks if args.empty?

    trunks = configured_trunks
    # Asked once, before removing anything, so each dead name is announced once. The
    # removal works on this list: a remainder of only dead names reads as empty, and
    # the next command would re-detect the branch just felled.
    live = live_trunks(trunks)
    # With no live configured trunk, the trunk in force is a detection. Asked only
    # then, since the ladder costs several `git` calls.
    detected = live.empty? ? detect_trunk_or_empty : ""
    args.each do |name|
      next if is_trunk?(name, trunks)

      # An unset key is what asks for detection, so "removing" the detected trunk
      # would change nothing. Point at registering the one wanted instead.
      if !detected.empty? && name == detected
        die("'#{name}' is auto-detected, not registered; run '#{PROG} init <branch>' or '#{PROG} plant <branch>' to register the trunk you want")
      end
      die("'#{name}' is not a trunk")
    end
    check_trunk_repeats!(args)

    # Order kept, so felling the primary promotes the next name.
    left = live.reject { |name| args.include?(name) }
    set_trunks(left)
    felled = green(args.join(", "))
    unless left.empty?
      info "felled #{felled}; trunk(s): #{left.join(", ")}"
      return nil
    end

    # Say which branch the next command will detect, or that none is left.
    # Detection reads refs only, never `stack.trunk`, so `detected` is still right
    # when it was asked.
    now = live.empty? ? detected : detect_trunk_or_empty
    if now.empty?
      info "felled #{felled}; no trunk left, and none to detect -- the next command will ask for '#{PROG} init <branch>'"
    else
      info "felled #{felled}; no trunk left -- the next command will auto-detect #{cyan(now)}"
    end
    nil
  end

  # Register anchors alongside the existing ones; with no arguments, list them.
  # Shaped like `plant`.
  # What `name`'s stacks go onto once it is an anchor, or "" when it is in no stack.
  # Untracked, it can still be the parent of other branches.
  def self.standby_parent(name, trunks, topology)
    parent = topology.parent_of(name)
    return parent unless parent.empty? && !topology.children_of(name).empty?

    containing_trunk(name, trunks)
  end

  # Dies unless `name`, stacked on `parent` (or "" when it is in no stack), only
  # marks where stacks start. Anything of its own would leave the graph with it,
  # while its children, moved to the trunk, still carried it.
  def self.refuse_adoption!(name, parent, trunks)
    return nil if parent.empty?

    die("'#{name}' is stacked on '#{parent}', not on a trunk; run '#{PROG} untrack' on it first") unless is_trunk?(parent, trunks)

    # Against the upstream too, whether or not restacks use it: a standby branch is
    # often moved to the remote's trunk while the local one lags behind.
    known = ["refs/heads/#{parent}"]
    upstream_rows([parent]).each do |row|
      up = tab_field(row, 1)
      known << up if git_ok("rev-parse --verify --quiet #{sh(up)}")
    end
    own = git_out("rev-list --count #{branch_ref(name)} --not #{known.map { |ref| sh(ref) }.join(" ")}")
    return nil if own == "0"

    die("'#{name}' has #{own} commit(s) that '#{parent}' does not, so it cannot be an anchor; " \
        "update '#{parent}' if it is behind, or move them to a branch of their own")
    nil
  end

  # Turn `anchor`, a branch stacks were grown on before it was registered, from
  # their parent into their anchor. Config only: the next `sync` moves them.
  def self.adopt_stacks!(anchor, parent, topology)
    mode = git_out("config --get branch.#{sh(anchor)}.stackSync")
    members = topology.order_branches(anchor).reject { |name| name == anchor }
    children = topology.children_of(anchor)
    children.each do |child|
      reparent_past!(child, anchor, parent)
      # Kept on a stack's bottom branch, which each of these now is.
      next if mode.empty? || !git_out("config --get branch.#{sh(child)}.stackSync").empty?

      set_sync_mode(child, mode)
    end
    members.each { |name| set_anchor(name, anchor) }
    untrack!(anchor)
    return nil if members.empty?

    mark_anchor_used(anchor)
    info "moved #{green(children.join(", "))} from '#{anchor}' onto #{cyan(parent)}"
    nil
  end

  def self.cmd_anchor(args)
    anchors = configured_anchors
    if args.empty?
      info(anchors.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{anchors.join(", ")}")
      return nil
    end

    refs = existing_branches
    trunks = trunk_branches
    topology = StackRepository.load_topology(trunks)
    args.each do |name|
      die("branch '#{name}' does not exist") unless refs.include?(name)
      die("trunk '#{name}' cannot be an anchor") if is_trunk?(name, trunks)
      die("'#{name}' is already an anchor") if anchors.include?(name)
      refuse_adoption!(name, standby_parent(name, trunks, topology), trunks)
    end
    die("duplicate anchor in '#{args.join(" ")}'") if args.uniq.length != args.length

    added = anchors + args
    set_anchors(added)
    args.each do |name|
      # Reloaded, since adopting one anchor moves the branches of the next.
      topology = StackRepository.load_topology(trunks)
      parent = standby_parent(name, trunks, topology)
      adopt_stacks!(name, parent, topology) unless parent.empty?
    end
    info "anchored #{green(args.join(", "))}; anchor(s): #{added.join(", ")}"
    nil
  end

  # Unregister anchors. Their stacks stay, as ordinary stacks on the trunk.
  def self.cmd_unanchor(args)
    anchors = configured_anchors
    return cmd_anchor(args) if args.empty?

    args.each do |name|
      die("'#{name}' is not an anchor") unless anchors.include?(name)
    end

    left = anchors.reject { |name| args.include?(name) }
    set_anchors(left)
    args.each { |name| release_anchor(name) }
    gone = green(args.join(", "))
    info(left.empty? ? "unanchored #{gone}; no anchor left" : "unanchored #{gone}; anchor(s): #{left.join(", ")}")
    nil
  end
end
