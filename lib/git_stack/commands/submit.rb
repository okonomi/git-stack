# frozen_string_literal: true

module GitStack
  module Commands
    # Push every branch of the current stack, parents first. Github mode then opens or
    # retargets their pull requests; local mode leaves those to the user, since they
    # need a host's API.
    #
    # A branch that cannot be pushed is warned about and the rest still go: a
    # half-pushed stack is better than none.
    class Submit < Command
      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        if trunks.member?(branch) || Stack::Anchors.registered?(branch)
          raise Error, "'#{branch}' is not in a stack; check out a branch of the stack to submit"
        end

        topology = Stack::Topology.load(trunks)
        raise Error, "'#{branch}' is not in a stack; check out a branch of the stack to submit" unless topology.tracked?(branch)

        root = topology.stack_root(branch)
        branches = topology.order_branches(root).select { topology.branch?(it) }
        remotes = remotes_of(branches)
        github = Stack::Branch.new(root).github?
        trunk_refs = Stack::TrunkRefs.load(trunks)
        check_github_ready!(branches, topology, trunk_refs) if github

        info "submitting stack rooted at #{cyan(root)}"
        push_all!(branches, remotes)
        open_pull_requests!(branches, topology, trunk_refs) if github
        info green("done.")
        nil
      end

      private

      # For every branch before the first push, so a missing remote stops the command
      # with nothing pushed.
      def remotes_of(branches)
        remotes = Stack::Push.remotes_for(branches)
        branches.each_with_index do |name, i|
          raise Error, "no remote to push '#{name}' to; add one with 'git remote add <name> <url>'" if remotes[i].empty?
        end
        remotes
      end

      # Checked before anything is pushed: GitHub refuses a pull request with no
      # commits, and the stack above it could not chain past the gap.
      def check_github_ready!(branches, topology, trunk_refs)
        Github.require_cli!
        topology.refuse_github_base!(branches.first)
        empty = branches.find { Git::Commits.count_beyond(Git::Branches.ref(it), [parent_ref(it, topology, trunk_refs)]) == 0 }
        raise Error, "'#{empty}' has no commits of its own; GitHub cannot open a pull request for it" unless empty.nil?

        nil
      end

      def push_all!(branches, remotes)
        failed = []
        branches.each_with_index do |name, i|
          push = Stack::Push.run(name, remotes[i])
          tell_pushed(push, name, remotes[i])
          failed << name unless push.pushed?
        end
        return if failed.empty?

        raise Error, "submit failed for #{failed.length} branch(es): #{failed.join(", ")}\n" \
                     "Deal with the branches warned about above, then re-run '#{PROG} submit'."
      end

      def tell_pushed(push, branch, remote)
        if push.stale? && !push.pushed?
          warning "not pushing '#{branch}': '#{remote}/#{branch}' has commits this branch does not include; " \
                  "fetch them and bring them in (or check they can go) first"
        elsif !push.pushed?
          warning "not pushing '#{branch}': #{push.reason}"
        elsif push.up_to_date?
          info dim("#{branch} is up to date on #{remote}")
        else
          info "pushed #{cyan(branch)} to #{cyan(remote)}#{" (new branch)" if push.new_branch?}"
        end
        nil
      end

      def open_pull_requests!(branches, topology, trunk_refs)
        owner = Github.owner
        numbers = branches.map { Github.pr!(owner, it, topology.parent_of(it), parent_ref(it, topology, trunk_refs)) }
        Github.stack!(numbers)
        nil
      end

      def parent_ref(branch, topology, trunk_refs) = trunk_refs.ref_of(topology.parent_of(branch))
    end
  end
end
