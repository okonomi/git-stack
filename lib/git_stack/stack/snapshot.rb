# frozen_string_literal: true

module GitStack
  module Stack
    # The topology plus ahead/behind counts, for rendering.
    #
    # Resolves no trunk for a branch without a parent: that would cost a `rev-list` per
    # trunk per node, in the scan built to keep `tree` off per-node subprocesses.
    # `Topology` drops the records that would need one (#73).
    class Snapshot
      attr_reader :topology

      class << self
        def load(trunks) = new(Topology.load(trunks), TrunkRefs.load(trunks))
      end

      def initialize(topology, trunk_refs)
        @topology = topology
        @trunk_refs = trunk_refs
        @distances = measure
      end

      # The upstream `trunk`'s children restack onto, or "" for the local branch.
      def upstream_of(trunk) = @trunk_refs.upstream_of(trunk)

      # The full ref `trunk`'s children restack onto.
      def ref_of(trunk) = @trunk_refs.ref_of(trunk)

      # How far `branch` is from its parent.
      def distance_of(branch) = @distances.between(parent_ref_of(branch), branch)

      private

      def parent_ref_of(branch) = @trunk_refs.ref_of(@topology.parent_of(branch))

      def measure
        refs = parent_refs
        Git::Distances.load(refs.keys, refs)
      end

      # branch -> its parent's ref. Apart from `measure` because a `{}` filled
      # and passed on in one body widens to untyped under Spinel.
      def parent_refs
        refs = {}
        @topology.tracked_branches.each do |name|
          refs[name] = parent_ref_of(name) if @topology.branch?(name) && @topology.branch?(@topology.parent_of(name))
        end
        refs
      end
    end
  end
end
