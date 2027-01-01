# frozen_string_literal: true

module GitStack
  module Stack
    # What to tell the user about a branch whose recorded parent is untracked
    # or missing.
    class ParentNote
      class << self
        # The note for a branch whose parent is untracked or missing, or "". The one
        # source of these sentences for `tree`, `parent` and `down`, so they cannot drift
        # (#85). The two cases are exclusive, so the order of the tests is meaningless.
        def of(branch, topology)
          parent = topology.parent_of(branch)
          return Output.yellow("(parent '#{parent}' is untracked)") if topology.untracked_parent?(branch)
          return Output.yellow("(parent '#{parent}' missing; run `#{PROG} sync`)") if topology.parent_missing?(branch)

          ""
        end

        # `of` on stderr, clear of `parent`'s scripted stdout.
        #
        # Checks for a recorded parent before building the topology, which costs two
        # repo-wide scans: `down` from a branch on a trunk, the most common command, has
        # no note to print.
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
