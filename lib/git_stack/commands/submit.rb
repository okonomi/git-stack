# frozen_string_literal: true

module GitStack
  # Ask GitHub to merge the current branch's pull request -- and, as GitHub merges
  # a stack, every one below it -- then return at once (ADR 0001 D5). The merge
  # runs on GitHub's side; `sync` takes in the result.
  #
  # Every branch up to here must be exactly what git-stack pushed, and the head
  # SHA is passed along, so GitHub merges what was reviewed and not a push made
  # since.
  def self.cmd_merge(_args)
    branch = current_branch
    topology = StackRepository.load_topology(trunk_branches)
    die("'#{branch}' is not in a stack; check out a branch of a github stack to merge") unless topology.tracked?(branch)
    root = topology.stack_root(branch)
    unless sync_mode_of(root) == "github"
      die("'#{PROG} merge' needs a github stack; merge on your hosting service, then run '#{PROG} sync'")
    end
    die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless gh_available?

    path = topology.order_branches(root)
    path = path[0..path.index(branch).to_i]
    path.each do |name|
      tip = git_out("rev-parse #{branch_ref(name)}")
      die("'#{name}' has commits git-stack has not pushed; run '#{PROG} submit' first") unless tip == get_pushed(name)
    end

    pr = gh_open_pr(gh_api("#{GH_REPO} --jq .owner.login"), branch)
    die("'#{branch}' has no open pull request; run '#{PROG} submit' first") if pr.empty?
    number = tab_head(pr)
    out = gh_api("-X PUT #{GH_REPO}/pulls/#{number}/merge-async -f #{sh("sha=#{get_pushed(branch)}")} " \
                 "--jq #{sh(".status + \"\\t\" + (.details.message // \"\")")}")
    status = tab_field(out, 0)
    die("GitHub refused to merge ##{number}: #{tab_field(out, 1)}") if status == "failed"

    below = path.length > 1 ? " with the #{path.length - 1} below it" : ""
    info "asked GitHub to merge ##{number} (#{cyan(branch)})#{below}: #{status}"
    info "it merges in the background; run '#{PROG} sync' to take in the result"
    nil
  end

  # Push every branch of the current stack, parents first, to its remote. No PR is
  # opened: that needs a host's API, which local mode leaves to the user.
  #
  # A branch that cannot be pushed is warned about and the rest still go, as
  # `restack` does with a skipped worktree: each push is a separate ref, and a
  # half-pushed stack is still better than none. The command then fails, naming
  # them. Every remote is resolved before the first push, so a missing one stops
  # the command with nothing pushed.
  def self.cmd_submit(_args)
    branch = current_branch
    trunks = trunk_branches
    if is_trunk?(branch, trunks) || configured_anchors.include?(branch)
      die("'#{branch}' is not in a stack; check out a branch of the stack to submit")
    end
    topology = StackRepository.load_topology(trunks)
    die("'#{branch}' is not in a stack; check out a branch of the stack to submit") unless topology.tracked?(branch)

    root = topology.stack_root(branch)
    branches = topology.order_branches(root).select { |name| topology.branch?(name) }
    remotes = branches.map { |name| push_remote_for(name) }
    branches.each_with_index do |name, i|
      die("no remote to push '#{name}' to; add one with 'git remote add <name> <url>'") if remotes[i].empty?
    end
    github = sync_mode_of(root) == "github"
    trunk_refs = TrunkRefs.load(trunks)
    if github
      die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless gh_available?
      # Checked before anything is pushed: GitHub refuses a pull request with no
      # commits, and the stack above it could not chain past the gap.
      empty = branches.find { |name| git_out("rev-list --count #{own_range(topology, trunk_refs, name)}") == "0" }
      die("'#{empty}' has no commits of its own; GitHub cannot open a pull request for it") unless empty.nil?
    end

    info "submitting stack rooted at #{cyan(root)}"
    failed = ""
    branches.each_with_index do |name, i|
      why = push_branch(name, remotes[i])
      next if why.empty?

      info "warning: not pushing '#{name}': #{why}"
      failed = "#{failed}#{name}\n"
    end
    names = unpack_lines(failed)
    unless names.empty?
      die("submit failed for #{names.length} branch(es): #{names.join(", ")}\n" \
          "Deal with the branches warned about above, then re-run '#{PROG} submit'.")
    end
    if github
      owner = gh_api("#{GH_REPO} --jq .owner.login")
      numbers = branches.map { |name| github_pr!(owner, name, topology.parent_of(name), own_range(topology, trunk_refs, name)) }
      github_stack!(numbers)
    end
    info green("done.")
    nil
  end

  # "<parent>..<branch>" as quoted revs: the commits `branch` adds over the parent
  # it is restacked onto (see `TrunkRefs#ref_of`).
  def self.own_range(topology, trunk_refs, branch)
    "#{sh(trunk_refs.ref_of(topology.parent_of(branch)))}..#{branch_ref(branch)}"
  end
end
