# frozen_string_literal: true

module GitStack
  class Git
    class Remotes
      class << self
        def names = Rows.unpack(Git.out("remote"))

        # The commit `branch` is at on `remote` as of the last fetch, or "".
        def tip_of(remote, branch) = Commits.sha_of("refs/remotes/#{remote}/#{branch}")

        # The branch `origin/HEAD` names, as it spells it, or "".
        #
        # Not `--short`, which answers `remotes/origin/<name>` when a local branch is
        # named `origin/<name>`.
        def default_branch
          Git.out("symbolic-ref --quiet refs/remotes/origin/HEAD").delete_prefix("refs/remotes/origin/")
        end
      end
    end
  end
end
