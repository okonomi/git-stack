# frozen_string_literal: true

module GitStack
  module Stack
    # Where a branch is pushed to, and pushing it there.
    class Push
      class << self
        # The remote `branch` is pushed to, in the order git itself picks one for a
        # plain `git push`, then `origin`, then a repository's only remote; "" when none
        # fits. Resolved here rather than left to `git push`, because the lease and the
        # refspec below name the remote explicitly.
        def remote_for(branch)
          remote = Git.out("config --get branch.#{Git.sh(branch)}.pushRemote")
          remote = Git.out("config --get remote.pushDefault") if remote.empty?
          remote = Git.out("config --get branch.#{Git.sh(branch)}.remote") if remote.empty?
          # "." is this repository, which a push cannot mean.
          remote = "" if remote == "."
          return remote unless remote.empty?

          remotes = Git.out("remote").split("\n").map(&:strip).reject(&:empty?)
          return "origin" if remotes.include?("origin")

          remotes.length == 1 ? remotes.first : ""
        end

        # Push `branch` to the same name on `remote`, never with a bare `--force`.
        # Returns "" on success, else why not.
        #
        # The lease expects the SHA git-stack last pushed. A branch it never pushed is
        # leased against the remote-tracking ref instead, with `--force-if-includes`, so
        # a push made outside git-stack does not leave the lease failing forever -- and
        # a ref merely refreshed by a background fetch does not count as seen.
        #
        # `LC_ALL=C` because the lease failure is told apart by git's message: the exit
        # status is only `$? == 0` under Spinel (see `Git.ok?`).
        def run(branch, remote)
          dst = "refs/heads/#{branch}"
          pushed = Config.pushed_of(branch)
          lease = pushed.empty? ? "--force-with-lease=#{Git.sh(dst)} --force-if-includes" : "--force-with-lease=#{Git.sh("#{dst}:#{pushed}")}"
          # Only when there is none: an upstream the user chose stays theirs.
          upstream = Git.out("config --get branch.#{Git.sh(branch)}.merge").empty? ? " --set-upstream" : ""
          # `--porcelain`, not `--quiet`, which also drops the status line that tells an
          # up-to-date ref ("=") from a pushed one.
          out = `LC_ALL=C git push --porcelain#{upstream} #{lease} #{Git.sh(remote)} #{Git.sh("#{dst}:#{dst}")} 2>&1`
          if $? == 0
            Git::Config.set("branch.#{branch}.stackPushed", Git.out("rev-parse #{Git::Branches.ref(branch)}"))
            status = Rows.unpack(out).find { it.include?("\t#{dst}:#{dst}\t") }
            flag = status.nil? ? "" : status[0]
            if flag == "="
              Output.info Output.dim("#{branch} is up to date on #{remote}")
            else
              Output.info "pushed #{Output.cyan(branch)} to #{Output.cyan(remote)}#{" (new branch)" if flag == "*"}"
            end
            return ""
          end
          if out.include?("stale info") || out.include?("remote ref updated since checkout")
            return "'#{remote}/#{branch}' has commits this branch does not include; fetch them and bring them in (or check they can go) first"
          end

          lines = Rows.unpack(out)
          lines.empty? ? "git push failed" : lines.last.strip
        end
      end
    end
  end
end
