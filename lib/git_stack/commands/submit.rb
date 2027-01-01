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
        if trunks.member?(branch) || Stack::Anchors.configured.include?(branch)
          die("'#{branch}' is not in a stack; check out a branch of the stack to submit")
        end
        @topology = Stack::Repository.load_topology(trunks)
        die("'#{branch}' is not in a stack; check out a branch of the stack to submit") unless @topology.tracked?(branch)

        root = @topology.stack_root(branch)
        branches = @topology.order_branches(root).select { @topology.branch?(it) }
        remotes = remotes_of(branches)
        github = Stack::Branch.new(root).github?
        @trunk_refs = Stack::TrunkRefs.load(trunks)
        check_github_ready!(branches) if github

        info "submitting stack rooted at #{cyan(root)}"
        push_all!(branches, remotes)
        open_pull_requests!(branches) if github
        info green("done.")
        nil
      end

      private

      # For every branch before the first push, so a missing remote stops the command
      # with nothing pushed.
      def remotes_of(branches)
        remotes = Stack::Push.remotes_for(branches)
        branches.each_with_index do |name, i|
          die("no remote to push '#{name}' to; add one with 'git remote add <name> <url>'") if remotes[i].empty?
        end
        remotes
      end

      # Checked before anything is pushed: GitHub refuses a pull request with no
      # commits, and the stack above it could not chain past the gap.
      def check_github_ready!(branches)
        Github.require_cli!
        @topology.refuse_github_base!(branches.first)
        empty = branches.find do |name|
          Git::Commits.count_beyond(Git::Branches.ref(name), [@trunk_refs.ref_of(@topology.parent_of(name))]) == 0
        end
        die("'#{empty}' has no commits of its own; GitHub cannot open a pull request for it") unless empty.nil?
        nil
      end

      def push_all!(branches, remotes)
        failed = []
        branches.each_with_index do |name, i|
          why = Stack::Push.run(name, remotes[i])
          next if why.empty?

          info "warning: not pushing '#{name}': #{why}"
          failed << name
        end
        return if failed.empty?

        die("submit failed for #{failed.length} branch(es): #{failed.join(", ")}\n" \
            "Deal with the branches warned about above, then re-run '#{PROG} submit'.")
        nil
      end

      def open_pull_requests!(branches)
        owner = Github.owner
        numbers = branches.map { |name| Github.pr!(owner, name, @topology.parent_of(name), own_range(name)) }
        Github.stack!(numbers)
        nil
      end

      # The commits `branch` adds over its parent, as "<parent>..<branch>" in quoted
      # revs.
      def own_range(branch)
        "#{Git.sh(@trunk_refs.ref_of(@topology.parent_of(branch)))}..#{Git.sh(Git::Branches.ref(branch))}"
      end
    end
  end
end
