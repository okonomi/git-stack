# frozen_string_literal: true

module GitStack
  module Stack
    class Push
      class << self
        # Whether `branch`, pushed to `remote`, is or was in a stack of this repository.
        #
        # A branch keeps its `stackPushed` when it leaves its stack. With the branch gone,
        # or renamed, that is gone too.
        def stacked_here?(branch, remote)
          return !Branch.new(branch).pushed.empty? if Git::Branches.exist?(branch)

          Git::Remotes.pushed_from_here?(remote, branch)
        end

        # The remote git itself picks for a plain `git push`, then `origin`, then a
        # repository's only one; "" when none fits. Resolved here because the lease and
        # the refspec have to name it.
        def remote_for(branch) = remotes_for([branch]).first

        # `remote_for` each of `branches`, in their order.
        def remotes_for(branches)
          recorded = branches.map { recorded_remote(it) }
          return recorded unless recorded.include?("")

          fallback = default_remote
          recorded.map { it.empty? ? fallback : it }
        end

        # The name `branch` was last pushed under, if it was renamed since, or "".
        #
        # Both are needed: the reflog keeps the rename after a push under the new name,
        # which moves the upstream, and an upstream of another name may be the user's
        # choice.
        def old_name_of(branch)
          return "" if Branch.new(branch).pushed.empty?

          upstream = Git::Branches.label(Settings.value_of("branch.#{branch}.merge"))
          return "" if upstream.empty? || upstream == branch

          Git::Renames.load.new_name_of(upstream) == branch ? upstream : ""
        end

        # Push `branch` to the same name on `remote`, and return the `Git::Push`.
        # `old_name` is `old_name_of` it.
        #
        # The lease expects the SHA git-stack last pushed, if it ever pushed it. git moved
        # that along with a rename, but it is where the old name is.
        def run(branch, remote, old_name)
          recorded = Branch.new(branch)
          renamed = !old_name.empty?
          # Only when there is none: an upstream the user chose stays theirs.
          upstream = renamed || Settings.value_of("branch.#{branch}.merge").empty?
          push = Git::Push.run(branch, remote, recorded.pushed, create: renamed, set_upstream: upstream)
          if push.pushed?
            # `--set-upstream` wrote settings.
            Settings.forget
            recorded.set_pushed(Git::Branches.tip_of(branch))
          end
          push
        end

        private

        def recorded_remote(branch)
          remote = Settings.value_of("branch.#{branch}.pushRemote")
          remote = Settings.value_of("remote.pushDefault") if remote.empty?
          remote = Settings.value_of("branch.#{branch}.remote") if remote.empty?
          # "." is this repository, which a push cannot mean.
          remote == "." ? "" : remote
        end

        def default_remote
          remotes = Git::Remotes.names
          return "origin" if remotes.include?("origin")

          remotes.length == 1 ? remotes.first : ""
        end
      end
    end
  end
end
