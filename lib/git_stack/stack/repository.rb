# frozen_string_literal: true

module GitStack
  module Stack
    # Reads config and refs, and builds the topology or the rendering snapshot from
    # them.
    class Repository
      class << self
        def load_topology(trunks)
          # Config before refs. The other way round, a branch created between the two and
          # already recorded as a parent would read as missing, and `sync` would move its
          # children onto a trunk.
          scan = Config.scan_parents
          branches = Git::Branches.all
          Topology.from_scan(branches, trunks, scan)
        end

        def load_snapshot(trunks)
          Snapshot.new(load_topology(trunks), TrunkRefs.load(trunks))
        end
      end
    end
  end
end
