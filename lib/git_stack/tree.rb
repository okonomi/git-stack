# frozen_string_literal: true

module GitStack
  # --- tree rendering ---------------------------------------------------------

  def self.tree_marker(branch, cur)
    branch == cur ? "*" : " "
  end

  # `default_code` is an SGR code, or "" for no colour.
  def self.tree_name(branch, cur, default_code)
    return bold(green(branch)) if branch == cur
    return branch if default_code.empty?

    paint(default_code, branch)
  end

  # The note for a branch whose parent is untracked or missing, or "". The one
  # source of these sentences for `tree`, `parent` and `down`, so they cannot drift
  # (#85). The two cases are exclusive, so the order of the tests is meaningless.
  def self.parent_note(branch, topology)
    parent = topology.parent_of(branch)
    return yellow("(parent '#{parent}' is untracked)") if topology.untracked_parent?(branch)
    return yellow("(parent '#{parent}' missing; run `#{PROG} sync`)") if topology.parent_missing?(branch)

    ""
  end

  # `parent_note` on stderr, clear of `parent`'s scripted stdout.
  #
  # Checks for a recorded parent before building the topology, which costs two
  # repo-wide scans: `down` from a branch on a trunk, the most common command, has
  # no note to print.
  def self.print_parent_note(branch, trunks)
    return nil if get_parent(branch).empty?

    note = parent_note(branch, StackRepository.load_topology(trunks))
    info note unless note.empty?
    nil
  end

  # One tree row, indented two spaces per `depth`, read from the snapshot alone.
  def self.print_tree_row(branch, depth, cur, snapshot, tag)
    extra = ""
    topology = snapshot.topology
    parent = topology.parent_of(branch)
    if !parent.empty? && topology.branch?(parent)
      behind, ahead = snapshot.ahead_behind_of(branch)
      # git without the batched atom: ask per branch.
      if behind < 0
        behind, ahead = ahead_behind(snapshot.parent_ref_of(branch), branch)
      end
      if behind > 0
        extra = yellow("(needs restack: #{behind} behind)")
      elsif ahead > 0
        extra = dim("(#{ahead} commit(s))")
      end
    end

    # A row whose parent is not drawn above it must say where it really rests, or
    # the subtree looks like it belongs to the trunk.
    note = parent_note(branch, topology)
    unless note.empty?
      extra = extra.empty? ? note : "#{extra} #{note}"
    end

    extra = "#{extra} #{tag}" unless tag.empty?
    puts "#{"  " * depth}#{tree_marker(branch, cur)} #{tree_name(branch, cur, "")} #{extra}"
    nil
  end

  # `root`'s subtree, `base` levels deep. `tree` passes base 0 for a trunk, skipping
  # the root row it styles itself, and base 1 for a detached root.
  def self.print_order(root, base, skip_root, cur, snapshot)
    snapshot.topology.each_preorder(root) do |branch, depth|
      next if skip_root && depth == 0

      # Only a root says its mode: every branch below shares it.
      tag = depth == 0 && sync_mode_of(branch) == "github" ? cyan("[github]") : ""
      print_tree_row(branch, depth + base, cur, snapshot, tag)
    end
    nil
  end

  def self.cmd_tree(_args)
    trunks = trunk_branches
    cur = current_branch_or_empty
    snapshot = StackRepository.load_snapshot(trunks)

    # Detached roots are drawn under the trunk `containing_trunk` assigns them --
    # the answer `up`'s menu uses, so a trunk never shows a choice its menu refuses
    # (#91). Resolved once per root before the loop; asking inside it would cost
    # trunks^2 x roots `rev-list`s.
    #
    # Parallel arrays rather than a Hash or a packed index, both of which widened
    # `print_order` and its callees to untyped.
    #
    # A phantom root has no answerable trunk and lands on the primary; `tree` still
    # has to draw it somewhere.
    roots = snapshot.topology.detached_roots
    homes = roots.map { |root| containing_trunk(root, trunks) }
    # Anchors are drawn under the trunk their history rests on, as detached roots
    # are, with the stacks that record them one level further in.
    anchors = live_anchors
    anchor_homes = anchors.map { |anchor| containing_trunk(anchor, trunks) }
    members = anchor_memberships
    trunks.each do |trunk|
      up = snapshot.upstream_of(trunk)
      label = up.empty? ? "(trunk)" : "(trunk, restacks onto #{ref_label(up)})"
      puts "#{tree_marker(trunk, cur)} #{tree_name(trunk, cur, "36")} #{dim(label)}"
      stacks = snapshot.topology.children_of(trunk)
      anchors.each_with_index do |anchor, i|
        next unless anchor_homes[i] == trunk

        mine = stacks.select { |root| members[root] == anchor }
        print_anchor_row(anchor, trunk, !mine.empty?, cur, snapshot)
        mine.each { |root| print_order(root, 2, false, cur, snapshot) }
      end
      stacks.each do |root|
        # A stack recording an anchor that is gone or unregistered is drawn as an
        # ordinary one, rather than vanishing from `tree`.
        anchor = members[root]
        next if !anchor.nil? && anchors.include?(anchor)

        print_order(root, 1, false, cur, snapshot)
      end
      roots.each_with_index do |root, i|
        print_order(root, 1, false, cur, snapshot) if homes[i] == trunk
      end
    end
  end

  # An anchor's heading in `tree`. It is not a node, so it is measured against the
  # trunk ref its stacks restack onto, and says whether `sync` has work to do.
  #
  # "done" needs the used mark: without it, an anchor whose stacks were all
  # deleted looks exactly like one nobody has stacked on yet.
  def self.print_anchor_row(anchor, trunk, has_stacks, cur, snapshot)
    up = snapshot.upstream_of(trunk)
    behind, _ahead = ahead_behind(up.empty? ? "refs/heads/#{trunk}" : up, anchor)
    label = dim("(anchor)")
    if !has_stacks && anchor_used?(anchor)
      label = green("(anchor, done)")
    elsif behind > 0
      label = yellow("(anchor, #{behind} behind; run `#{PROG} sync`)")
    end
    puts "  #{tree_marker(anchor, cur)} #{tree_name(anchor, cur, "")} #{label}"
    nil
  end
end
