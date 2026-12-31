# frozen_string_literal: true

module GitStack
  module Stack
    # Reads config and refs, and builds the topology or the rendering snapshot from
    # them.
    class Repository
      def self.load_topology(trunks)
        # Config before refs, as it always was, so a ref/config change racing the
        # command behaves as it always has.
        scan = Config.scan_parents
        branches = Git::Branches.all
        Topology.from_scan(branches, trunks, scan)
      end

      def self.load_snapshot(trunks)
        Snapshot.new(load_topology(trunks), TrunkRefs.load(trunks))
      end
    end
  end
end
