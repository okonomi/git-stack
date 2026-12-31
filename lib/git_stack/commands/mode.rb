# frozen_string_literal: true

module GitStack
  module Commands
    # Show the current stack's sync-mode, or set it on every branch of the stack.
    class Mode < Command
      def initialize(args)
        @want = GitStack.arg0(args)
        nil
      end

      def run
        branch = GitStack.current_branch
        topology = StackRepository.load_topology(GitStack.trunk_branches)
        die("'#{branch}' is not in a stack; check out a branch of a stack to see or set its mode") unless topology.tracked?(branch)

        if @want.empty?
          puts GitStack.sync_mode_of(branch)
          return nil
        end
        die("mode must be local or github, not '#{@want}'") unless SYNC_MODES.include?(@want)

        change!(branch, topology)
        nil
      end

      private

      # Switching back to local only changes the local mode; the GitHub stack is left
      # as it is.
      def change!(branch, topology)
        root = topology.stack_root(branch)
        members = topology.order_branches(root).select { |name| topology.branch?(name) }
        refuse_github!(root, members, topology) if @want == "github"
        was = GitStack.sync_mode_of(branch)
        members.each { |name| GitStack.set_sync_mode(name, @want) }
        info "stack rooted at #{cyan(root)} is now #{green(@want)}"
        GitStack.follow_trunk_upstream_for_github if @want == "github"
        GitStack.github_register!(topology, members) if @want == "github" && was != "github"
        nil
      end

      # Dies where github mode could not work: on a stack that forks (GitHub's stacks
      # are linear), with no remote to push to, or without gh.
      def refuse_github!(root, members, topology)
        fork = members.find { |name| topology.children_of(name).length > 1 }
        unless fork.nil?
          die("'#{fork}' has #{topology.children_of(fork).join(", ")} on it; a github stack must be linear")
        end
        die("no remote to push '#{root}' to; add one with 'git remote add <name> <url>'") if GitStack.push_remote_for(root).empty?
        die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless GitStack.gh_available?
        nil
      end
    end
  end
end
