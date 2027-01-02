# frozen_string_literal: true

module GitStack
  module Stack
    class ParentNote
      class << self
        # The note for a branch whose parent is untracked or missing, or "". Shared by
        # `tree`, `parent` and `down`, so they cannot drift (#85).
        def of(branch, topology)
          parent = topology.parent_of(branch)
          return Color.yellow("(parent '#{parent}' is untracked)") if topology.untracked_parent?(branch)
          return Color.yellow("(parent '#{parent}' missing; run `#{PROG} sync`)") if topology.parent_missing?(branch)

          ""
        end

        # The same, for a caller with no topology. Looks for a recorded parent first, as
        # most calls have none and the topology costs two repo-wide scans.
        def look_up(branch, trunks)
          return "" if Branch.new(branch).parent.empty?

          of(branch, Repository.load_topology(trunks))
        end
      end
    end
  end
end
