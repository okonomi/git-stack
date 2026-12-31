# frozen_string_literal: true

module GitStack
  module Commands
    # Draw every stack under the trunk it rests on.
    class Tree < Command
      def run
        trunks = GitStack.trunk_branches
        @cur = GitStack.current_branch_or_empty
        @snapshot = StackRepository.load_snapshot(trunks)
        place_roots(trunks)
        place_anchors(trunks)

        trunks.each do |trunk|
          print_trunk_row(trunk)
          stacks = @snapshot.topology.children_of(trunk)
          print_anchors(trunk, stacks)
          print_stacks(stacks)
          print_detached(trunk)
        end
        nil
      end

      private

      # Detached roots are drawn under the trunk `containing_trunk` assigns them --
      # the answer `up`'s menu uses, so a trunk never shows a choice its menu refuses
      # (#91). Resolved once per root, before `run` goes through the trunks; asking
      # there would cost trunks^2 x roots `rev-list`s.
      #
      # Parallel arrays rather than a Hash or a packed index, both of which widened
      # `print_order` and its callees to untyped.
      #
      # A phantom root has no answerable trunk and lands on the primary; `tree` still
      # has to draw it somewhere.
      def place_roots(trunks)
        @roots = @snapshot.topology.detached_roots
        @root_homes = @roots.map { |root| GitStack.containing_trunk(root, trunks) }
        nil
      end

      # Anchors are drawn under the trunk their history rests on, as detached roots
      # are, with the stacks that record them one level further in.
      def place_anchors(trunks)
        @anchors = GitStack.live_anchors
        @anchor_homes = @anchors.map { |anchor| GitStack.containing_trunk(anchor, trunks) }
        @members = GitStack.anchor_memberships
        nil
      end

      def print_trunk_row(trunk)
        up = @snapshot.upstream_of(trunk)
        label = up.empty? ? "(trunk)" : "(trunk, restacks onto #{GitStack.ref_label(up)})"
        puts "#{marker(trunk)} #{styled_name(trunk, "36")} #{dim(label)}"
        nil
      end

      def print_anchors(trunk, stacks)
        @anchors.each_with_index do |anchor, i|
          next unless @anchor_homes[i] == trunk

          mine = stacks.select { |root| @members[root] == anchor }
          print_anchor_row(anchor, trunk, !mine.empty?)
          mine.each { |root| print_order(root, 2) }
        end
        nil
      end

      def print_stacks(stacks)
        stacks.each do |root|
          # A stack recording an anchor that is gone or unregistered is drawn as an
          # ordinary one, rather than vanishing from `tree`.
          anchor = @members[root]
          next if !anchor.nil? && @anchors.include?(anchor)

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

      # An anchor's heading. It is not a node, so it is measured against the trunk ref
      # its stacks restack onto, and says whether `sync` has work to do.
      #
      # "done" needs the used mark: without it, an anchor whose stacks were all
      # deleted looks exactly like one nobody has stacked on yet.
      def print_anchor_row(anchor, trunk, has_stacks)
        up = @snapshot.upstream_of(trunk)
        behind, _ahead = GitStack.ahead_behind(up.empty? ? "refs/heads/#{trunk}" : up, anchor)
        label = dim("(anchor)")
        if !has_stacks && GitStack.anchor_used?(anchor)
          label = green("(anchor, done)")
        elsif behind > 0
          label = yellow("(anchor, #{behind} behind; run `#{PROG} sync`)")
        end
        puts "  #{marker(anchor)} #{styled_name(anchor, "")} #{label}"
        nil
      end

      # `root` and its subtree, `base` levels deep.
      def print_order(root, base)
        @snapshot.topology.each_preorder(root) do |branch, depth|
          # Only a root says its mode: every branch below shares it.
          tag = depth == 0 && GitStack.sync_mode_of(branch) == "github" ? cyan("[github]") : ""
          print_branch_row(branch, depth + base, tag)
        end
        nil
      end

      # Indented two spaces per `depth`.
      def print_branch_row(branch, depth, tag)
        extra = progress(branch)
        # A row whose parent is not drawn above it must say where it really rests, or
        # the subtree looks like it belongs to the trunk.
        note = GitStack.parent_note(branch, @snapshot.topology)
        unless note.empty?
          extra = extra.empty? ? note : "#{extra} #{note}"
        end

        extra = "#{extra} #{tag}" unless tag.empty?
        puts "#{"  " * depth}#{marker(branch)} #{styled_name(branch, "")} #{extra}"
        nil
      end

      # How far `branch` is from its parent, or "" when there is nothing to say. Read
      # from the snapshot, so that a row costs no `git` call.
      def progress(branch)
        parent = @snapshot.topology.parent_of(branch)
        return "" if parent.empty? || !@snapshot.topology.branch?(parent)

        behind, ahead = @snapshot.ahead_behind_of(branch)
        # git without the batched atom: ask per branch.
        if behind < 0
          behind, ahead = GitStack.ahead_behind(@snapshot.parent_ref_of(branch), branch)
        end
        return yellow("(needs restack: #{behind} behind)") if behind > 0
        return dim("(#{ahead} commit(s))") if ahead > 0

        ""
      end

      def marker(branch)
        branch == @cur ? "*" : " "
      end

      # `default_code` is an SGR code, or "" for no colour.
      def styled_name(branch, default_code)
        return bold(green(branch)) if branch == @cur
        return branch if default_code.empty?

        GitStack.paint(default_code, branch)
      end
    end
  end
end
