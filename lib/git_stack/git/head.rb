# frozen_string_literal: true

module GitStack
  class Git
    class Head
      class << self
        # Check out `branch`. Returns "" or git's reason.
        #
        # A bare name: `Branches.ref` would detach HEAD.
        def move_to(branch) = Git.error("checkout #{Git.sh(branch)}")

        # A restack leaves HEAD on the last branch it replayed.
        def return_to!(home, verb)
          err = move_to(home)
          return if err.empty?

          Output.die("#{verb} completed, but returning to '#{home}' failed;\n" \
                     "you are now on '#{branch_or_empty}'. Check out '#{home}' manually. #{Git.says(err)}")
          nil
        end

        # `move_to`, with git's own "Switched to branch" shown to the user.
        def checkout!(branch)
          Output.die("failed to check out '#{branch}'") unless Git.run("checkout #{Git.sh(branch)}")
        end

        # The current branch, or "" when detached.
        #
        # Not `--short`, which answers `heads/<name>` when a tag shares the name (#93).
        # Then resolved to the spelling git stores: on a case-insensitive filesystem,
        # HEAD can say `Feat-A` for `feat-a` (#106).
        def branch_or_empty
          ref = Git.out("symbolic-ref --quiet HEAD")
          return "" if ref.empty?

          name = ref.delete_prefix("refs/heads/")
          # HEAD outside `refs/heads/`: no branch to resolve, so returned whole.
          return name if name == ref

          # "" for an unborn branch, whose only spelling is HEAD's own.
          stored = Branches.stored_name(name)
          stored.empty? ? name : stored
        end

        def branch = require_branch(branch_or_empty)

        # `branch`'s guard, for a caller already holding HEAD.
        def require_branch(head)
          return head unless head.empty?

          # A rebase detaches HEAD, so a re-run before the conflict is dealt with lands
          # here.
          if Worktrees.path_exists?(".", "rebase-merge") || Worktrees.path_exists?(".", "rebase-apply")
            Output.die("a rebase is in progress; finish it with 'git rebase --continue' or drop it with 'git rebase --abort' first")
          end
          Output.die("you are in 'detached HEAD' state; check out a branch first")
          head
        end
      end
    end
  end
end
