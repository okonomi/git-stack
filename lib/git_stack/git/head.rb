# frozen_string_literal: true

module GitStack
  class Git
    # The branch checked out here, and moving to another. Where a branch sits in other
    # worktrees is `Worktrees`' business.
    class Head
      class << self
        # Check `home` out again: a restack leaves HEAD on the last branch it replayed.
        def return_to!(home, verb)
          err = Git.error("checkout #{Git.sh(home)}")
          return if err.empty?

          Output.die("#{verb} completed, but returning to '#{home}' failed;\n" \
                     "you are now on '#{branch_or_empty}'. Check out '#{home}' manually. #{Git.says(err)}")
          nil
        end

        # A bare name, not `Branches.ref`, which would detach HEAD (see there).
        def checkout!(branch)
          Output.die("failed to check out '#{branch}'") unless Git.run("checkout #{Git.sh(branch)}")
        end

        # The current branch, or "" when detached.
        #
        # Strips `refs/heads/` itself rather than asking for `--short`, which stops
        # shortening once the name is ambiguous: a tag named after the branch makes it
        # answer `heads/<name>` (#93).
        #
        # Then resolved to the spelling git stores. On a case-insensitive filesystem
        # `git checkout Feat-A` succeeds against `feat-a` and records `Feat-A` in HEAD,
        # while every reader here compares refnames exactly (#106). `%(HEAD)` is no help:
        # git compares HEAD's stored string the same way.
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

        # `Head.branch`'s guard, for a caller already holding HEAD -- reading it can
        # cost more than one `git` call, so it is read once (see `Commands::Drop`).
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
