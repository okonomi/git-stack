# frozen_string_literal: true

module GitStack
  class Git
    # Which branches other worktrees held when this was loaded.
    #
    # git refuses to check out, or to rebase by name, a branch another worktree holds.
    # Such a branch is rewritten from inside its worktree (`git -C <path>`), which needs
    # no checkout at all.
    class Worktrees
      class << self
        # `here` is the current worktree's branch, left out because the usual
        # checkout-and-rebase handles it.
        def load(here)
          new(other_checkouts(here))
        end

        private

        # branch -> worktree path. Apart from `load` because a `{}` filled and passed to
        # `new` in one body widens to untyped under Spinel.
        def other_checkouts(here)
          held = {}
          path = ""
          Rows.unpack(Git.out("worktree list --porcelain")).each do |line|
            if line.start_with?("worktree ")
              path = line.delete_prefix("worktree ")
            else
              name = line_branch(line, path)
              held[name] = path unless name.empty? || name == here
            end
          end
          held
        end

        # The branch a `worktree list --porcelain` line says `path` holds, or "". A
        # worktree mid-rebase lists as `detached`, yet git still refuses the branch
        # being rebased, so that one is read from the rebase itself.
        def line_branch(line, path)
          return line.delete_prefix("branch refs/heads/") if line.start_with?("branch refs/heads/")

          line == "detached" ? Worktree.new(path).rebased_branch : ""
        end
      end

      def initialize(held)
        @held = held
      end

      # The other worktree holding `branch`. Not `found?` when it is free to check out
      # here.
      def holder_of(branch) = Worktree.new(@held[branch] || "")
    end
  end
end
