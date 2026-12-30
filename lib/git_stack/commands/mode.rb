# frozen_string_literal: true

module GitStack
  # Show the current stack's sync-mode, or set it on every branch of the stack.
  #
  # github is refused where it could not work: on a stack that forks (GitHub's
  # stacks are linear), with no remote to push to, or without gh. Switching back
  # to local only changes the local mode; the GitHub stack is left as it is.
  def self.cmd_mode(args)
    branch = current_branch
    topology = StackRepository.load_topology(trunk_branches)
    die("'#{branch}' is not in a stack; check out a branch of a stack to see or set its mode") unless topology.tracked?(branch)

    want = arg0(args)
    if want.empty?
      puts sync_mode_of(branch)
      return nil
    end
    die("mode must be local or github, not '#{want}'") unless SYNC_MODES.include?(want)

    root = topology.stack_root(branch)
    members = topology.order_branches(root).select { |name| topology.branch?(name) }
    if want == "github"
      fork = members.find { |name| topology.children_of(name).length > 1 }
      unless fork.nil?
        die("'#{fork}' has #{topology.children_of(fork).join(", ")} on it; a github stack must be linear")
      end
      die("no remote to push '#{root}' to; add one with 'git remote add <name> <url>'") if push_remote_for(root).empty?
      die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless gh_available?
    end
    was = sync_mode_of(branch)
    members.each { |name| set_sync_mode(name, want) }
    info "stack rooted at #{cyan(root)} is now #{green(want)}"
    follow_trunk_upstream_for_github if want == "github"
    github_register!(topology, members) if want == "github" && was != "github"
    nil
  end
end
