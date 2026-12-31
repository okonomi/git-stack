# frozen_string_literal: true

module GitStack
  module Stack
    # The topology plus ahead/behind counts, for rendering.
    #
    # Holds no trunk: resolving one per node would cost a `rev-list` per trunk per
    # node, in the scan built to keep `tree` off per-node subprocesses. The rows that
    # once needed one are dropped by `load` (#73).
    class Snapshot
      attr_reader :topology

      # `trunk_refs` is a `TrunkRefs`, so `tree` measures a trunk child against
      # the same ref `restack` would replay it onto.
      def initialize(topology, trunk_refs)
        @topology = topology
        @trunk_refs = trunk_refs
        @ab = Git::AheadBehind.index(scan_ahead_behind)
        nil
      end

      # The full ref `branch` is measured against (see `TrunkRefs#ref_of`).
      def parent_ref_of(branch)
        @trunk_refs.ref_of(@topology.parent_of(branch))
      end

      # The upstream `trunk`'s children restack onto, or "" for the local branch.
      def upstream_of(trunk)
        @trunk_refs.upstream_of(trunk)
      end

      # [behind, ahead]; [-1, -1] tells the renderer to ask per branch instead (git
      # without the batched atom).
      def ahead_behind_of(branch)
        packed = @ab[branch]
        return [-1, -1] if packed.nil?

        fields = packed.split("\t")
        return [-1, -1] if fields.length != 2

        [fields[0].to_i, fields[1].to_i]
      end

      def scan_ahead_behind
        pairs = ""
        @topology.tracked_branches.each do |name|
          next unless @topology.branch?(name)

          parent = @topology.parent_of(name)
          next unless @topology.branch?(parent)

          pairs = "#{pairs}#{name}\t#{@trunk_refs.ref_of(parent)}\n"
        end

        result = ""
        Rows.unpack(pairs).each_slice(Git::AheadBehind::CHUNK) do |chunk|
          result = "#{result}#{Git::AheadBehind.batch(Rows.pack(chunk))}"
        end
        result
      end
    end
  end
end
