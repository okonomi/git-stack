# frozen_string_literal: true

module GitStack
  class Git
    # A rebase of `branch`, run in the other worktree that holds it, or here when none
    # does.
    class Rebase
      def initialize(branch, worktree)
        @branch = branch
        @at = worktree.git_options
        # Bare, as git checks it out (see `Branches.ref`). In another worktree it is
        # already checked out, and naming it is what git refuses.
        @target = worktree.found? ? "" : " #{Git.sh(branch)}"
      end

      # Replay the commits above `base`, or those git finds missing when that is "", onto
      # the ref `onto`. Returns "" or git's reason, after which it may be left stopped.
      #
      # `maintain` is whether git may start its automatic maintenance. Without it, there
      # is no `git maintenance run --auto` of our own instead, which would run even where
      # the user has turned `maintenance.auto` off.
      def replay(onto, base, maintain:)
        option = maintain ? "" : "-c maintenance.auto=false "
        from = base.empty? ? Git.sh(onto) : "--onto #{Git.sh(onto)} #{Git.sh(base)}"
        Git.error("#{@at}#{option}rebase --quiet #{from}#{@target}")
      end

      # Whether it stopped at a conflict. Read from the index, not from git's message,
      # which is translated; an abort clears it.
      def conflicted?
        !Git.out_or_empty("#{@at}diff --name-only --diff-filter=U").empty?
      end

      def abort!
        Git.ok?("#{@at}rebase --abort")
        nil
      end
    end
  end
end
