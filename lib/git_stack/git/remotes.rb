# frozen_string_literal: true

module GitStack
  class Git
    class Remotes
      class << self
        def names = Rows.unpack(Git.out("remote"))

        # The commit `branch` is at on `remote` as of the last fetch, or "".
        def tip_of(remote, branch) = Commits.sha_of(Rev.new("refs/remotes/#{remote}/#{branch}"))

        # Whether `remote` answers, now, that it has no `branch`. False when it cannot be
        # asked.
        def lacks?(remote, branch)
          out = `#{Git.command("ls-remote #{Git.sh(remote)} #{Git.sh(Branches.ref(branch))}")} 2>/dev/null && echo end`
          out.strip == "end"
        end

        # The branch `origin/HEAD` names, as it spells it, or "".
        #
        # Not `--short`, which answers `remotes/origin/<name>` when a local branch is
        # named `origin/<name>`.
        def default_branch
          Git.out("symbolic-ref --quiet refs/remotes/origin/HEAD").delete_prefix("refs/remotes/origin/")
        end

        # Whether `branch` was pushed to `remote` from this repository, as the reflog of its
        # remote-tracking ref tells. That outlives the branch here.
        def pushed_from_here?(remote, branch)
          return false if tip_of(remote, branch).empty?

          ref = "refs/remotes/#{remote}/#{branch}"
          !Git.out("log -1 --walk-reflogs --format=%gs --grep-reflog='^update by push' #{Git.sh(ref)} --").empty?
        end
      end
    end
  end
end
