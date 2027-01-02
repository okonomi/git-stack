# frozen_string_literal: true

module GitStack
  module Stack
    class Push
      class << self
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

        # Push `branch` to the same name on `remote`. Returns "" on success, else why
        # not.
        #
        # The lease expects the SHA git-stack last pushed, if it ever pushed it.
        def run(branch, remote)
          recorded = Branch.new(branch)
          # Only when there is none: an upstream the user chose stays theirs.
          lacks_upstream = Settings.value_of("branch.#{branch}.merge").empty?
          push = Git::Push.run(branch, remote, recorded.pushed, set_upstream: lacks_upstream)
          if push.pushed?
            # `--set-upstream` wrote settings.
            Settings.forget
            recorded.set_pushed(Git::Commits.sha_of(Git::Branches.ref(branch)))
            if push.up_to_date?
              Output.info Color.dim("#{branch} is up to date on #{remote}")
            else
              Output.info "pushed #{Color.cyan(branch)} to #{Color.cyan(remote)}#{" (new branch)" if push.new_branch?}"
            end
            return ""
          end
          return push.reason unless push.stale?

          "'#{remote}/#{branch}' has commits this branch does not include; fetch them and bring them in (or check they can go) first"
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
