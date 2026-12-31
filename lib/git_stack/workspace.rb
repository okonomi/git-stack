# frozen_string_literal: true

module GitStack
  # What a command that moves branches works on: the topology, the branches other
  # worktrees hold, what a trunk's children go onto, and `home`, the branch to end on
  # ("" from a detached HEAD).
  #
  # Never changed once built: a command that rewrites the stack asks for a `reload`
  # and hands that on, so what is built from the new one reads no old topology.
  class Workspace
    def initialize(topology, worktrees, trunk_refs, home)
      @topology = topology
      @worktrees = worktrees
      @trunk_refs = trunk_refs
      @home = home
      nil
    end

    def topology
      @topology
    end

    def worktrees
      @worktrees
    end

    def trunk_refs
      @trunk_refs
    end

    def home
      @home
    end

    # The same with the topology read again, and `home` to end on. The worktrees and
    # the trunk refs are kept: rewriting the stack changes neither.
    def reload(home)
      Workspace.new(Repository.load_topology(@topology.trunks), @worktrees, @trunk_refs, home)
    end

    # The worktree `branch` is checked out in, this one included, or "". git refuses to
    # move a branch under a worktree, so one that is held has to be moved in there.
    #
    # HEAD is asked, not `@home`: a replay leaves HEAD on the last branch it rebased, and
    # a `reset` meant for `@home` would then move that one.
    def path_of(branch)
      branch == GitStack.current_branch_or_empty ? GitStack.git_out("rev-parse --show-toplevel") : @worktrees.holder_of(branch)
    end
  end
end
