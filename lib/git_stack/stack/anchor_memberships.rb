# frozen_string_literal: true

module GitStack
  module Stack
    # Which anchor each branch records (`stackAnchor`), read for every branch at once:
    # `tree` would otherwise spend a `git config` per row. The anchor need not still
    # exist or be registered.
    class AnchorMemberships
      class << self
        def load
          new(recorded_anchors)
        end

        private

        # branch -> anchor. A method of its own because a `{}` filled and passed to `new`
        # in one body widens to untyped under Spinel.
        def recorded_anchors
          anchors = {}
          scan = Git.out("config --get-regexp '^branch\\..*\\.stackanchor$'")
          Rows.unpack(scan).each do |line|
            key, value = line.split(" ", 2)
            next if value.nil? || value.strip.empty?

            anchors[key.delete_prefix("branch.").delete_suffix(".stackanchor")] = value.strip
          end
          anchors
        end
      end

      def initialize(anchors)
        @anchors = anchors
      end

      # The anchor `branch` records, or "".
      def anchor_of(branch) = @anchors[branch] || ""

      # Every branch that records `anchor`, whether or not it still exists.
      def branches_on(anchor)
        @anchors.keys.select { |branch| anchor_of(branch) == anchor }
      end

      # The roots of the stacks created on `anchor`, sorted: what `up` offers from it,
      # and what `sync` takes in its scope. Live branches only, since `up` checks one
      # out.
      def stacks_on(anchor, topology)
        roots = topology.tracked_branches.select do |name|
          anchor_of(name) == anchor && topology.branch?(name) && topology.trunk?(topology.parent_of(name))
        end
        roots.sort
      end
    end
  end
end
