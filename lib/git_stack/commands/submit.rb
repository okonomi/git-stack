# frozen_string_literal: true

module GitStack
  module Commands
    # Push every branch of the current stack, parents first, to its remote. No PR is
    # opened: that needs a host's API, which local mode leaves to the user.
    #
    # A branch that cannot be pushed is warned about and the rest still go, as
    # `restack` does with a skipped worktree: each push is a separate ref, and a
    # half-pushed stack is still better than none. The command then fails, naming
    # them. Every remote is resolved before the first push, so a missing one stops
    # the command with nothing pushed.
    class Submit < Command
      def run
        branch = GitStack.current_branch
        trunks = GitStack.trunk_branches
        if GitStack.is_trunk?(branch, trunks) || GitStack.configured_anchors.include?(branch)
          die("'#{branch}' is not in a stack; check out a branch of the stack to submit")
        end
        @topology = StackRepository.load_topology(trunks)
        die("'#{branch}' is not in a stack; check out a branch of the stack to submit") unless @topology.tracked?(branch)

        root = @topology.stack_root(branch)
        branches = @topology.order_branches(root).select { |name| @topology.branch?(name) }
        remotes = remotes_of(branches)
        github = GitStack.sync_mode_of(root) == "github"
        @trunk_refs = TrunkRefs.load(trunks)
        check_github_ready!(branches) if github

        info "submitting stack rooted at #{cyan(root)}"
        push_all!(branches, remotes)
        open_pull_requests!(branches) if github
        info green("done.")
        nil
      end

      private

      # The remote each branch goes to. Dies if one has none.
      def remotes_of(branches)
        remotes = branches.map { |name| GitStack.push_remote_for(name) }
        branches.each_with_index do |name, i|
          die("no remote to push '#{name}' to; add one with 'git remote add <name> <url>'") if remotes[i].empty?
        end
        remotes
      end

      # Checked before anything is pushed: GitHub refuses a pull request with no
      # commits, and the stack above it could not chain past the gap.
      def check_github_ready!(branches)
        die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless GitStack.gh_available?
        empty = branches.find { |name| GitStack.git_out("rev-list --count #{own_range(name)}") == "0" }
        die("'#{empty}' has no commits of its own; GitHub cannot open a pull request for it") unless empty.nil?
        nil
      end

      def push_all!(branches, remotes)
        failed = ""
        branches.each_with_index do |name, i|
          why = GitStack.push_branch(name, remotes[i])
          next if why.empty?

          info "warning: not pushing '#{name}': #{why}"
          failed = "#{failed}#{name}\n"
        end
        names = GitStack.unpack_lines(failed)
        return nil if names.empty?

        die("submit failed for #{names.length} branch(es): #{names.join(", ")}\n" \
            "Deal with the branches warned about above, then re-run '#{PROG} submit'.")
        nil
      end

      def open_pull_requests!(branches)
        owner = GitStack.gh_api("#{GH_REPO} --jq .owner.login")
        numbers = branches.map { |name| GitStack.github_pr!(owner, name, @topology.parent_of(name), own_range(name)) }
        GitStack.github_stack!(numbers)
        nil
      end

      # "<parent>..<branch>" as quoted revs: the commits `branch` adds over the parent
      # it is restacked onto (see `TrunkRefs#ref_of`).
      def own_range(branch)
        "#{GitStack.sh(@trunk_refs.ref_of(@topology.parent_of(branch)))}..#{GitStack.branch_ref(branch)}"
      end
    end
  end
end
