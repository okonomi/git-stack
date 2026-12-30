# frozen_string_literal: true

module GitStack
  # --- push -------------------------------------------------------------------

  # The remote `branch` is pushed to, in the order git itself picks one for a
  # plain `git push`, then `origin`, then a repository's only remote; "" when none
  # fits. Resolved here rather than left to `git push`, because the lease and the
  # refspec below name the remote explicitly.
  def self.push_remote_for(branch)
    remote = git_out("config --get branch.#{sh(branch)}.pushRemote")
    remote = git_out("config --get remote.pushDefault") if remote.empty?
    remote = git_out("config --get branch.#{sh(branch)}.remote") if remote.empty?
    # "." is this repository, which a push cannot mean.
    remote = "" if remote == "."
    return remote unless remote.empty?

    remotes = git_out("remote").split("\n").map { |line| line.strip }.reject { |name| name.empty? }
    return "origin" if remotes.include?("origin")

    remotes.length == 1 ? remotes[0] : ""
  end

  # The SHA git-stack last pushed `branch` at, or "".
  def self.get_pushed(branch)
    git_out("config --get branch.#{sh(branch)}.stackPushed")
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
  # status is only `$? == 0` under Spinel (see `git_ok`).
  def self.push_branch(branch, remote)
    dst = "refs/heads/#{branch}"
    pushed = get_pushed(branch)
    lease = pushed.empty? ? "--force-with-lease=#{sh(dst)} --force-if-includes" : "--force-with-lease=#{sh("#{dst}:#{pushed}")}"
    # Only when there is none: an upstream the user chose stays theirs.
    upstream = git_out("config --get branch.#{sh(branch)}.merge").empty? ? " --set-upstream" : ""
    # `--porcelain`, not `--quiet`, which also drops the status line that tells an
    # up-to-date ref ("=") from a pushed one.
    out = `LC_ALL=C git push --porcelain#{upstream} #{lease} #{sh(remote)} #{sh("#{dst}:#{dst}")} 2>&1`
    if $? == 0
      git_config_write("branch.#{sh(branch)}.stackPushed #{sh(git_out("rev-parse #{branch_ref(branch)}"))}")
      status = unpack_lines(out).find { |line| line.include?("\t#{dst}:#{dst}\t") }
      flag = status.nil? ? "" : status[0, 1]
      if flag == "="
        info dim("#{branch} is up to date on #{remote}")
      else
        info "pushed #{cyan(branch)} to #{cyan(remote)}#{flag == "*" ? " (new branch)" : ""}"
      end
      return ""
    end
    if out.include?("stale info") || out.include?("remote ref updated since checkout")
      return "'#{remote}/#{branch}' has commits this branch does not include; fetch them and bring them in (or check they can go) first"
    end

    lines = unpack_lines(out)
    lines.empty? ? "git push failed" : lines[lines.length - 1].strip
  end
end
