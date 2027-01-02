# frozen_string_literal: true

module GitStack
  module Commands
    # Draw every stack under the trunk it rests on.
    class Tree < Command
      def run
        trunks = Stack::Trunks.load
        @cur = Git::Head.branch_or_empty
        @snapshot = Stack::Snapshot.load(trunks)
        place_roots(trunks)
        place_anchors(trunks)

        trunks.names.each do |trunk|
          print_trunk_row(trunk)
          stacks = @snapshot.topology.children_of(trunk)
          print_anchors(trunk, stacks)
          print_stacks(stacks)
          print_detached(trunk)
        end
        nil
      end

      private

      # Under the trunk `Stack::Trunks#containing` assigns, as in `up`'s menu, so a
      # trunk never shows a root its menu refuses (#91).
      #
      # Parallel arrays rather than a Hash, which widens `print_order` and its callees
      # to untyped.
      def place_roots(trunks)
        @roots = @snapshot.topology.detached_roots
        @root_homes = @roots.map { trunks.containing(it) }
        nil
      end

      def place_anchors(trunks)
        @anchors = Stack::Anchors.configured
        @anchor_homes = @anchors.map { trunks.containing(it) }
        @memberships = Stack::AnchorMemberships.load
        nil
      end

      def print_trunk_row(trunk)
        up = @snapshot.upstream_of(trunk)
        label = up.empty? ? "(trunk)" : "(trunk, restacks onto #{Git::Branches.label(up)})"
        puts "#{marker(trunk)} #{styled_name(trunk, "36")} #{dim(label)}"
        nil
      end

      def print_anchors(trunk, stacks)
        @anchors.each_with_index do |anchor, i|
          next unless @anchor_homes[i] == trunk

          mine = stacks.select { @memberships.anchor_of(it) == anchor }
          print_anchor_row(anchor, trunk, mine.any?)
          mine.each { print_order(it, 2) }
        end
        nil
      end

      def print_stacks(stacks)
        stacks.each do |root|
          # A stack recording an anchor that is gone or unregistered is drawn as an
          # ordinary one, rather than vanishing from `tree`.
          next if @anchors.include?(@memberships.anchor_of(root))

          print_order(root, 1)
        end
        nil
      end

      def print_detached(trunk)
        @roots.each_with_index do |root, i|
          print_order(root, 1) if @root_homes[i] == trunk
        end
        nil
      end

      # Measured against the trunk ref its stacks restack onto. "done" needs the used
      # mark: an anchor whose stacks were all deleted looks exactly like one nobody has
      # stacked on yet.
      def print_anchor_row(anchor, trunk, has_stacks)
        behind = Git::Distance.between(@snapshot.ref_of(trunk), anchor).behind
        label = dim("(anchor)")
        if !has_stacks && Stack::Branch.new(anchor).anchor_used?
          label = green("(anchor, done)")
        elsif behind > 0
          label = yellow("(anchor, #{behind} behind; run `#{PROG} sync`)")
        end
        puts "  #{marker(anchor)} #{styled_name(anchor, "")} #{label}"
        nil
      end

      def print_order(root, base)
        @snapshot.topology.each_preorder(root) do |branch, depth|
          # Only a root says its mode: every branch below shares it.
          tag = depth == 0 && Stack::Branch.new(branch).github? ? cyan("[github]") : ""
          print_branch_row(branch, depth + base, tag)
        end
        nil
      end

      def print_branch_row(branch, depth, tag)
        extra = progress(branch)
        # A row whose parent is not drawn above it must say where it really rests, or
        # the subtree looks like it belongs to the trunk.
        note = Stack::ParentNote.of(branch, @snapshot.topology)
        unless note.empty?
          extra = extra.empty? ? note : "#{extra} #{note}"
        end

        extra = "#{extra} #{tag}" unless tag.empty?
        puts "#{"  " * depth}#{marker(branch)} #{styled_name(branch, "")} #{extra}"
        nil
      end

      # How far `branch` is from its parent, or "". Read from the snapshot, so that a
      # row costs no `git` call.
      def progress(branch)
        parent = @snapshot.topology.parent_of(branch)
        return "" if parent.empty? || !@snapshot.topology.branch?(parent) || !@snapshot.topology.branch?(branch)

        distance = @snapshot.distance_of(branch)
        return yellow("(needs restack: #{distance.behind} behind)") if distance.behind > 0
        return dim("(#{distance.ahead} commit(s))") if distance.ahead > 0

        ""
      end

      def marker(branch)
        branch == @cur ? "*" : " "
      end

      # `default_code` is an SGR code, or "" for no colour.
      def styled_name(branch, default_code)
        return bold(green(branch)) if branch == @cur
        return branch if default_code.empty?

        Color.paint(default_code, branch)
      end
    end
  end
end
