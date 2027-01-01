# frozen_string_literal: true

module GitStack
  module Stack
    # What a command that moves branches works on. `home` is the branch to end on, ""
    # from a detached HEAD.
    #
    # Never changed once built: a command that rewrites the stack hands on a `reload`,
    # so that nothing reads the old topology.
    class Workspace
      attr_reader :topology, :worktrees, :trunk_refs, :home

      class << self
        # Not for `Commands::Sync`, which has to fetch before the trunk refs are read.
        def load(topology, home)
          new(topology, Git::Worktrees.load(home), TrunkRefs.load(topology.trunks), home)
        end
      end

      def initialize(topology, worktrees, trunk_refs, home)
        @topology = topology
        @worktrees = worktrees
        @trunk_refs = trunk_refs
        @home = home
      end

      # The worktrees and the trunk refs are kept: rewriting the stack changes neither.
      def reload(home)
        Workspace.new(Repository.load_topology(@topology.trunks), @worktrees, @trunk_refs, home)
      end

      # The worktree `branch` is checked out in, this one included, or "". HEAD is
      # asked, not `@home`: a replay leaves HEAD on the last branch it rebased, and a
      # `reset` meant for `@home` would then move that one.
      def path_of(branch)
        branch == Git::Head.branch_or_empty ? Git.out("rev-parse --show-toplevel") : @worktrees.holder_of(branch)
      end
    end
  end
end
