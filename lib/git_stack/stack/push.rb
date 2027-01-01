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
        # The lease expects the SHA git-stack last pushed. A branch it never pushed is
        # leased against the remote-tracking ref, with `--force-if-includes`: a ref
        # merely refreshed by a background fetch does not count as seen.
        #
        # `LC_ALL=C` because the lease failure is told apart by git's message.
        def run(branch, remote)
          dst = "refs/heads/#{branch}"
          pushed = Branch.new(branch).pushed
          lease = pushed.empty? ? "--force-with-lease=#{Git.sh(dst)} --force-if-includes" : "--force-with-lease=#{Git.sh("#{dst}:#{pushed}")}"
          # Only when there is none: an upstream the user chose stays theirs.
          upstream = Settings.value_of("branch.#{branch}.merge").empty? ? " --set-upstream" : ""
          # `--porcelain`, not `--quiet`, which also drops the status line that tells an
          # up-to-date ref ("=") from a pushed one.
          args = "--porcelain#{upstream} #{lease} #{Git.sh(remote)} #{Git.sh("#{dst}:#{dst}")}"
          Output.debug("git push #{args}")
          out = `LC_ALL=C git push #{args} 2>&1`
          if $? == 0
            # `--set-upstream` wrote settings.
            Settings.forget
            Branch.new(branch).set_pushed(Git.out("rev-parse #{Git::Branches.ref(branch)}"))
            status = Rows.unpack(out).find { it.include?("\t#{dst}:#{dst}\t") }
            flag = status.nil? ? "" : status[0]
            if flag == "="
              Output.info Color.dim("#{branch} is up to date on #{remote}")
            else
              Output.info "pushed #{Color.cyan(branch)} to #{Color.cyan(remote)}#{" (new branch)" if flag == "*"}"
            end
            return ""
          end
          if out.include?("stale info") || out.include?("remote ref updated since checkout")
            return "'#{remote}/#{branch}' has commits this branch does not include; fetch them and bring them in (or check they can go) first"
          end

          refusal(out)
        end

        private

        # Why a push failed, from all it printed. A server's reason comes before git's own
        # lines, and `--porcelain` ends with "Done" even then.
        def refusal(out)
          lines = Rows.unpack(out).map(&:strip).reject { it == "Done" || it.start_with?("To ") }
          lines = lines.map { it.start_with?("!\t") ? Rows.field(it, 2) : it }
          lines.empty? ? "git push failed" : Git.says(lines.join("\n"))
        end

        def recorded_remote(branch)
          remote = Settings.value_of("branch.#{branch}.pushRemote")
          remote = Settings.value_of("remote.pushDefault") if remote.empty?
          remote = Settings.value_of("branch.#{branch}.remote") if remote.empty?
          # "." is this repository, which a push cannot mean.
          remote == "." ? "" : remote
        end

        def default_remote
          remotes = Git.out("remote").split("\n").map(&:strip).reject(&:empty?)
          return "origin" if remotes.include?("origin")

          remotes.length == 1 ? remotes.first : ""
        end
      end
    end
  end
end
