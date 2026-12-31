# frozen_string_literal: true

module GitStack
  module Stack
    # Which anchor each branch records (`stackAnchor`), read for every branch at once:
    # `tree` would otherwise spend a `git config` per row. The anchor need not still
    # exist or be registered.
    class AnchorMemberships
      def self.load
        new(recorded_anchors)
      end

      # branch -> anchor. Apart from `load` for the reason
      # `Git::Worktrees.other_checkouts` is.
      def self.recorded_anchors
        anchors = {}
        scan = Git.out("config --get-regexp '^branch\\..*\\.stackanchor$'")
        Rows.unpack(scan).each do |line|
          space = line.index(" ")
          next if space.nil?

          value = line[(space + 1)..-1].strip
          next if value.empty?

          anchors[line[0...space].sub(/^branch\./, "").sub(/\.stackanchor$/, "")] = value
        end
        anchors
      end

      def initialize(anchors)
        @anchors = anchors
        nil
      end

      # The anchor `branch` records, or "".
      def anchor_of(branch)
        anchor = @anchors[branch]
        anchor.nil? ? "" : anchor
      end

      # Every branch that records `anchor`, whether or not it still exists.
      def branches_on(anchor)
        @anchors.keys.select { |branch| anchor_of(branch) == anchor }
      end

      # The roots of the stacks created on `anchor`, sorted: what `up` offers from it,
      # and what `sync` takes in its scope. Live branches only, since `up` checks one
      # out.
      def stacks_on(anchor, topology)
        topology.tracked_branches.select do |name|
          anchor_of(name) == anchor && topology.branch?(name) && topology.trunk?(topology.parent_of(name))
        end.sort
      end
    end
  end
end
