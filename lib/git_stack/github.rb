# frozen_string_literal: true

module GitStack
  # --- GitHub -----------------------------------------------------------------

  # github mode talks to GitHub through `gh api`, never over HTTP itself: gh
  # brings TLS, auth and the repository's owner/name (`{owner}/{repo}`), and
  # `--jq` hands back the one value needed, so no JSON is parsed here.

  # `gh api <args>`'s trimmed stdout. Dies with gh's own reason when it fails: a
  # half-made GitHub stack is reported, not papered over.
  def self.gh_api(args)
    # stderr apart from the answer, not `2>&1`: gh prints hints there beside a
    # success, and the answer goes into the next command line. Shown only on
    # failure, when it holds the reason.
    out = `err=$(mktemp) || exit 1; #{sh(gh_command)} api #{args} 2>"$err"; rc=$?; [ $rc = 0 ] || cat "$err"; rm -f "$err"; exit $rc`
    return out.strip if $? == 0

    lines = unpack_lines(out)
    reasons = lines.select { |line| line.start_with?("gh: ") }
    reasons = lines if reasons.empty?
    die("gh api failed: #{reasons.empty? ? args : reasons[reasons.length - 1].strip}")
    ""
  end

  GH_REPO = "repos/{owner}/{repo}"

  # The open pull request whose head is `branch`, as "<number>\t<base>", or "".
  def self.gh_open_pr(owner, branch)
    out = gh_api("-X GET #{GH_REPO}/pulls -f #{sh("head=#{owner}:#{branch}")} -f state=open " \
                 "--jq #{sh(".[] | \"\\(.number)\\t\\(.base.ref)\"")}")
    lines = unpack_lines(out)
    lines.empty? ? "" : lines[0]
  end

  # A new pull request's title and body, by `gh pr create --fill`'s rule: one
  # commit gives its subject and body, several give the branch name and their
  # subjects. `range` is "<parent>..<branch>" as revs.
  def self.pr_fill_title(branch, range)
    subjects = unpack_lines(git_out("log --reverse --format=%s #{range}"))
    subjects.length == 1 ? subjects[0] : branch
  end

  #
  # A single commit's trailers (`Co-Authored-By:`, `Signed-off-by:`) are left out:
  # they credit the commit, and on a pull request they read as body text. Which
  # lines are trailers is git's call (`%(trailers)`), not a pattern here: git
  # counts only a last paragraph made of them, so a "Key: value" line elsewhere
  # stays.
  def self.pr_fill_body(range)
    subjects = unpack_lines(git_out("log --reverse --format=%s #{range}"))
    return subjects.map { |subject| "- #{subject}" }.join("\n") if subjects.length != 1

    body = git_out("log -1 --format=%b #{range}")
    trailers = unpack_lines(git_out("log -1 #{sh("--format=%(trailers:only,unfold)")} #{range}"))
    return body if trailers.empty?

    paragraphs = body.split("\n\n")
    last = unpack_lines(paragraphs[paragraphs.length - 1])
    return body unless last.reject { |line| trailers.include?(line.strip) }.empty?

    paragraphs[0...(paragraphs.length - 1)].join("\n\n").strip
  end

  # The number of `branch`'s open pull request, opening one onto `parent` when
  # there is none and retargeting one based elsewhere: a GitHub stack needs each
  # pull request based on the head of the one below. `range` is as in
  # `pr_fill_title`.
  def self.github_pr!(owner, branch, parent, range)
    found = gh_open_pr(owner, branch)
    if found.empty?
      number = gh_api("-X POST #{GH_REPO}/pulls -f #{sh("head=#{branch}")} -f #{sh("base=#{parent}")} " \
                      "-f #{sh("title=#{pr_fill_title(branch, range)}")} -f #{sh("body=#{pr_fill_body(range)}")} --jq .number")
      info "opened ##{number} for #{cyan(branch)} onto #{cyan(parent)}"
      return number
    end

    number = tab_head(found)
    if tab_tail(found) != parent
      gh_api("-X PATCH #{GH_REPO}/pulls/#{number} -f #{sh("base=#{parent}")} --jq .number")
      info "retargeted ##{number} (#{cyan(branch)}) onto #{cyan(parent)}"
    end
    number
  end

  def self.pr_list(numbers)
    numbers.map { |number| "##{number}" }.join(", ")
  end

  # Make `numbers` -- this stack's pull requests, bottom first -- one GitHub
  # stack: create it, or extend the one the bottom pull request is in.
  #
  # A GitHub stack that is not a prefix of this one (a pull request added or
  # removed on github.com) is warned about and left alone: the local stack is
  # the source of truth, but rewriting GitHub's would undo someone's change
  # there. A single pull request needs no stack.
  def self.github_stack!(numbers)
    stack = gh_api("#{GH_REPO}/pulls/#{numbers[0]} --jq #{sh(".stack.number // empty")}")
    if stack.empty?
      return nil if numbers.length < 2

      fields = numbers.map { |number| " -F #{sh("pull_requests[]=#{number}")}" }.join("")
      stack = gh_api("-X POST #{GH_REPO}/stacks#{fields} --jq .number")
      info "created GitHub stack ##{stack}: #{pr_list(numbers)}"
      return nil
    end

    have = unpack_lines(gh_api("#{GH_REPO}/stacks/#{stack} " \
                               "--jq #{sh(".pull_requests[] | select(.state == \"open\") | .number")}"))
    return nil if have == numbers

    if have.length < numbers.length && numbers[0...have.length] == have
      rest = numbers[have.length..-1]
      fields = rest.map { |number| " -F #{sh("pull_requests[]=#{number}")}" }.join("")
      gh_api("-X POST #{GH_REPO}/stacks/#{stack}/add#{fields} --jq .number")
      info "added #{pr_list(rest)} to GitHub stack ##{stack}"
      return nil
    end

    info "warning: GitHub stack ##{stack} holds #{pr_list(have)}, but this stack is #{pr_list(numbers)}; " \
         "leaving it as it is -- fix it on github.com, or run '#{PROG} mode local'"
    nil
  end

  # `branch`'s newest pull request of any state, as "<number>\t<state>\t<merged_at>"
  # (merged_at "" unless merged), or "".
  def self.gh_last_pr(owner, branch)
    out = gh_api("-X GET #{GH_REPO}/pulls -f #{sh("head=#{owner}:#{branch}")} -f state=all " \
                 "--jq #{sh(".[] | \"\\(.number)\\t\\(.state)\\t\\(.merged_at // \"\")\"")}")
    lines = unpack_lines(out)
    lines.empty? ? "" : lines[0]
  end

  # Move `branch` from `old` to `sha`, where it is checked out if it is, and
  # return "" or why it could not. `reset --keep` there, not `--hard`: it refuses
  # rather than discards a local change the move would touch.
  def self.move_branch!(branch, sha, old, here, held)
    wt = branch == here ? git_out("rev-parse --show-toplevel") : worktree_of(held, branch)
    if wt.empty?
      return "" if git_ok("update-ref #{sh("refs/heads/#{branch}")} #{sh(sha)} #{sh(old)}")

      return "its ref moved while this ran"
    end
    busy = worktree_busy_reason(wt)
    return "its worktree '#{wt}' #{busy}" unless busy.empty?
    err = git_error("#{worktree_at(wt)}reset --quiet --keep #{sh(sha)}")
    err.empty? ? "" : "resetting it in '#{wt}' failed. #{git_says(err)}"
  end

  # `sync` for a github stack: take in what GitHub did instead of restacking
  # (ADR 0001 D5), since GitHub rebases the stack itself when its bottom merges,
  # and a local restack on top would only fight it.
  #
  # A branch whose pull request merged is dropped as `drop` would -- its children
  # reconnect to its parent -- but its ref is kept. Every other branch is moved to
  # its remote tip, unless that would lose local commits: then it is skipped with
  # the branches above it, as `restack` skips a busy worktree. The base and the
  # pushed SHA are re-recorded on the remote tip, or the next restack would replay
  # from a base GitHub's rebase left behind.
  #
  # Returns the skipped branches, packed, for `report_skipped!`.
  def self.github_take_in!(root, trunks, topology, here, held, onto, fetched)
    remote = push_remote_for(root)
    unless !remote.empty? && fetch_once(remote, fetched)
      info "warning: skipping github stack '#{root}': fetching its remote failed"
      return pack_lines(topology.order_branches(root))
    end
    owner = gh_api("#{GH_REPO} --jq .owner.login")
    skipped = ""
    # A Hash for `key?`, not a Set: see `climb_to_root`.
    blocked = {}
    # A dropped branch -> the parent its children now have.
    moved_to = {}
    topology.order_branches(root).each do |branch|
      next unless topology.branch?(branch)

      parent = topology.parent_of(branch)
      parent = containing_trunk(branch, trunks) if !topology.trunk?(parent) && !topology.branch?(parent)
      parent = moved_to[parent] while moved_to.key?(parent)
      if blocked.key?(parent)
        info "warning: skipping '#{branch}': its parent '#{parent}' was skipped"
        blocked[branch] = true
        skipped = "#{skipped}#{branch}\n"
        next
      end
      set_parent(branch, parent) if parent != topology.parent_of(branch)

      pr = gh_last_pr(owner, branch)
      unless tab_field(pr, 2).empty?
        untrack!(branch)
        moved_to[branch] = parent
        topology.children_of(branch).each { |child| set_parent(child, parent) }
        info "'#{branch}': ##{tab_head(pr)} merged; dropped it from the stack (the branch is kept; 'git branch -D #{branch}' removes it)"
        next
      end

      tip = git_out("rev-parse --verify --quiet #{sh("refs/remotes/#{remote}/#{branch}")}")
      if tip.empty?
        info "warning: '#{remote}/#{branch}' does not exist; leaving '#{branch}' as it is"
        next
      end
      local = git_out("rev-parse #{branch_ref(branch)}")
      if local != tip
        # Safe to move only when nothing local would be lost: what git-stack last
        # pushed, or something the remote tip already contains.
        unless local == get_pushed(branch) || git_ok("merge-base --is-ancestor #{sh(local)} #{sh(tip)}")
          info "warning: skipping '#{branch}': it has commits not on '#{remote}/#{branch}'; " \
               "run '#{PROG} submit' to push them, or reset it to '#{remote}/#{branch}'"
          blocked[branch] = true
          skipped = "#{skipped}#{branch}\n"
          next
        end
        why = move_branch!(branch, tip, local, here, held)
        unless why.empty?
          info "warning: skipping '#{branch}': #{why}"
          blocked[branch] = true
          skipped = "#{skipped}#{branch}\n"
          next
        end
        info "'#{branch}': took in #{cyan("#{remote}/#{branch}")} as GitHub left it"
      end
      git_config_write("branch.#{sh(branch)}.stackPushed #{sh(tip)}")
      ref = parent_ref(parent, onto)
      on_parent = git_ok("merge-base --is-ancestor #{sh(ref)} #{sh(tip)}")
      set_base(branch, on_parent ? git_out("rev-parse #{sh(ref)}") : git_out("merge-base #{sh(ref)} #{sh(tip)}"))
    end
    skipped
  end

  # Turn `stack.trunkUpstream` on for a stack just made github, so it follows the
  # trunk GitHub merges into rather than a local one nobody pulled. Written, not
  # implied, so it shows in `git config`; and repo-wide, as the setting is, which
  # the notice says. An explicit false is the user's choice and is only warned
  # about.
  def self.follow_trunk_upstream_for_github
    if git_out("config --get stack.trunkUpstream").empty?
      git_config_write("stack.trunkUpstream true")
      info "set stack.trunkUpstream to true, so github stacks follow the trunk GitHub merges into " \
           "(this applies to every stack in the repository)"
    elsif !trunk_upstream_enabled?
      info "warning: stack.trunkUpstream is false, so this stack restacks onto the local trunk, " \
           "not the one GitHub merges into; unset it to follow the remote"
    end
    nil
  end

  # On switching a stack to github, gather the pull requests it already has into
  # one GitHub stack (ADR 0001 D4). Only the run from the bottom that has them
  # counts: a GitHub stack cannot skip a layer, and `submit` opens the rest.
  def self.github_register!(topology, members)
    owner = gh_api("#{GH_REPO} --jq .owner.login")
    found = members.map { |name| gh_open_pr(owner, name) }
    count = found.index { |row| row.empty? }
    count = found.length if count.nil?
    numbers = found[0...count].map { |row| tab_head(row) }
    numbers.each_with_index do |number, i|
      parent = topology.parent_of(members[i])
      next if tab_tail(found[i]) == parent

      gh_api("-X PATCH #{GH_REPO}/pulls/#{number} -f #{sh("base=#{parent}")} --jq .number")
      info "retargeted ##{number} (#{cyan(members[i])}) onto #{cyan(parent)}"
    end
    github_stack!(numbers) unless numbers.empty?
    left = members.length - count
    info "#{left} branch(es) have no pull request yet; '#{PROG} submit' opens them" if left > 0
    nil
  end
end
