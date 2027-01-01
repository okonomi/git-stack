# frozen_string_literal: true

module GitStack
  module Stack
    # Which anchor each branch records. The anchor need not still exist.
    class AnchorMemberships
      class << self
        def load
          new(Context.settings.by_branch("stackAnchor"))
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

      # The roots of the stacks created on `anchor`. Live branches only, since `up`
      # checks one out.
      def stacks_on(anchor, topology)
        roots = topology.tracked_branches.select do |name|
          anchor_of(name) == anchor && topology.branch?(name) && topology.trunk?(topology.parent_of(name))
        end
        roots.sort
      end
    end
  end
end
