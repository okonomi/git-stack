# frozen_string_literal: true

module GitStack
  module Stack
    class ParentNote
      class << self
        # The note for a branch whose parent is untracked or missing, or "". Shared by
        # `tree`, `parent` and `down`, so they cannot drift (#85).
        def of(branch, topology)
          parent = topology.parent_of(branch)
          return Output.yellow("(parent '#{parent}' is untracked)") if topology.untracked_parent?(branch)
          return Output.yellow("(parent '#{parent}' missing; run `#{PROG} sync`)") if topology.parent_missing?(branch)

          ""
        end

        # On stderr, clear of `parent`'s scripted stdout. Looks for a recorded parent
        # first, as most calls have none and the topology costs two repo-wide scans.
        def show(branch, trunks)
          return if Config.parent_of(branch).empty?

          note = of(branch, Repository.load_topology(trunks))
          Output.info note unless note.empty?
          nil
        end
      end
    end
  end
end
