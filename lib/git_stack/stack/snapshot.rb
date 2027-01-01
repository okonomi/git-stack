# frozen_string_literal: true

module GitStack
  module Stack
    # The topology plus ahead/behind counts, for rendering.
    #
    # Resolves no trunk for a branch without a parent: that would cost a `rev-list` per
    # trunk per node, in the scan built to keep `tree` off per-node subprocesses.
    # `Topology#load` drops the rows that would need one (#73).
    class Snapshot
      attr_reader :topology

      # `trunk_refs` is a `TrunkRefs`, so `tree` measures a trunk child against
      # the same ref `restack` would replay it onto.
      def initialize(topology, trunk_refs)
        @topology = topology
        @trunk_refs = trunk_refs
        @ab = scan_ahead_behind
      end

      # The full ref `branch` is measured against (see `TrunkRefs#ref_of`).
      def parent_ref_of(branch) = @trunk_refs.ref_of(@topology.parent_of(branch))

      # The upstream `trunk`'s children restack onto, or "" for the local branch.
      def upstream_of(trunk) = @trunk_refs.upstream_of(trunk)

      # [behind, ahead]; [-1, -1] tells the renderer to ask per branch instead (git
      # without the batched atom).
      def ahead_behind_of(branch)
        packed = @ab[branch]
        return [-1, -1] if packed.nil?

        fields = packed.split("\t")
        return [-1, -1] if fields.length != 2

        fields.map(&:to_i)
      end

      def scan_ahead_behind
        measured = @topology.tracked_branches.select do |name|
          @topology.branch?(name) && @topology.branch?(@topology.parent_of(name))
        end
        parent_refs = {}
        measured.each { |name| parent_refs[name] = parent_ref_of(name) }
        Git::AheadBehind.batch(measured, parent_refs)
      end
    end
  end
end
