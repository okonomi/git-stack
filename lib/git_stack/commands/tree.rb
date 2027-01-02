# frozen_string_literal: true

module GitStack
  module Commands
    # Draw every stack under the trunk it rests on.
    class Tree < Command
      def run
        trunks = Stack::Trunks.load
        cur = Git::Head.branch_or_empty
        snapshot = Stack::Snapshot.load(trunks)
        # Under the trunk `Stack::Trunks#containing` assigns, as in `up`'s menu, so a
        # trunk never shows a root its menu refuses (#91).
        roots = snapshot.topology.detached_roots
        root_homes = roots.map { trunks.containing(it) }
        anchors = Stack::Anchors.configured
        anchor_homes = anchors.map { trunks.containing(it) }
        memberships = Stack::AnchorMemberships.load

        trunks.names.each do |trunk|
          print_trunk_row(trunk, snapshot, cur)
          stacks = snapshot.topology.children_of(trunk)
          at_home(trunk, anchors, anchor_homes).each do |anchor|
            mine = stacks.select { memberships.anchor_of(it) == anchor }
            print_anchor_row(anchor, trunk, mine.any?, snapshot, cur)
            mine.each { print_order(it, 2, snapshot, cur) }
          end
          # A stack recording an anchor that is gone or unregistered is drawn as an
          # ordinary one, rather than vanishing from `tree`.
          ordinary = stacks.reject { anchors.include?(memberships.anchor_of(it)) }
          ordinary.each { print_order(it, 1, snapshot, cur) }
          at_home(trunk, roots, root_homes).each { print_order(it, 1, snapshot, cur) }
        end
        nil
      end

      private

      # Those of `names` whose entry in `homes` is `trunk`. Parallel arrays rather than a
      # Hash, which widens `print_order` and its callees to untyped.
      def at_home(trunk, names, homes)
        here = []
        names.each_with_index { |name, i| here << name if homes[i] == trunk }
        here
      end

      def print_trunk_row(trunk, snapshot, cur)
        up = snapshot.upstream_of(trunk)
        label = up.empty? ? "(trunk)" : "(trunk, restacks onto #{Git::Branches.label(up)})"
        puts "#{marker(trunk, cur)} #{styled_name(trunk, "36", cur)} #{dim(label)}"
        nil
      end

      # Measured against the trunk ref its stacks restack onto. "done" needs the used
      # mark: an anchor whose stacks were all deleted looks exactly like one nobody has
      # stacked on yet.
      def print_anchor_row(anchor, trunk, has_stacks, snapshot, cur)
        behind = Git::Distance.between(snapshot.ref_of(trunk), anchor).behind
        label = dim("(anchor)")
        if !has_stacks && Stack::Branch.new(anchor).anchor_used?
          label = green("(anchor, done)")
        elsif behind > 0
          label = yellow("(anchor, #{behind} behind; run `#{PROG} sync`)")
        end
        puts "  #{marker(anchor, cur)} #{styled_name(anchor, "", cur)} #{label}"
        nil
      end

      def print_order(root, base, snapshot, cur)
        snapshot.topology.each_preorder(root) do |branch, depth|
          # Only a root says its mode: every branch below shares it.
          tag = depth == 0 && Stack::Branch.new(branch).github? ? cyan("[github]") : ""
          print_branch_row(branch, depth + base, tag, snapshot, cur)
        end
        nil
      end

      def print_branch_row(branch, depth, tag, snapshot, cur)
        extra = progress(branch, snapshot)
        # A row whose parent is not drawn above it must say where it really rests, or
        # the subtree looks like it belongs to the trunk.
        note = Stack::ParentNote.of(branch, snapshot.topology)
        unless note.empty?
          extra = extra.empty? ? note : "#{extra} #{note}"
        end

        extra = "#{extra} #{tag}" unless tag.empty?
        puts "#{"  " * depth}#{marker(branch, cur)} #{styled_name(branch, "", cur)} #{extra}"
        nil
      end

      # How far `branch` is from its parent, or "". Read from the snapshot, so that a
      # row costs no `git` call.
      def progress(branch, snapshot)
        parent = snapshot.topology.parent_of(branch)
        return "" if parent.empty? || !snapshot.topology.branch?(parent) || !snapshot.topology.branch?(branch)

        distance = snapshot.distance_of(branch)
        return yellow("(needs restack: #{distance.behind} behind)") if distance.behind > 0
        return dim("(#{distance.ahead} commit(s))") if distance.ahead > 0

        ""
      end

      def marker(branch, cur)
        branch == cur ? "*" : " "
      end

      # `default_code` is an SGR code, or "" for no colour.
      def styled_name(branch, default_code, cur)
        return bold(green(branch)) if branch == cur
        return branch if default_code.empty?

        Color.paint(default_code, branch)
      end
    end
  end
end
