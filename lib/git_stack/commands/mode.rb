# frozen_string_literal: true

module GitStack
  module Commands
    # Show the current stack's sync-mode, or set it on every branch of the stack.
    class Mode < Command
      def initialize(args)
        super
        @want = Operands.arg0(args)
      end

      def max_operands = 1

      def run
        branch = Git::Head.branch
        topology = Stack::Topology.load(Stack::Trunks.load)
        raise Error, "'#{branch}' is not in a stack; check out a branch of a stack to see or set its mode" unless topology.tracked?(branch)

        if @want.empty?
          puts Stack::Branch.new(branch).sync_mode
          return
        end
        raise Error, "mode must be local or github, not '#{@want}'" unless Stack::Branch::SYNC_MODES.include?(@want)

        change!(branch, topology)
        nil
      end

      private

      # Switching back to local only changes the local mode; the GitHub stack is left
      # as it is.
      def change!(branch, topology)
        root = topology.stack_root(branch)
        members = topology.order_branches(root).select { topology.branch?(it) }
        refuse_github!(root, members, topology) if @want == "github"
        was = Stack::Branch.new(branch).sync_mode
        Stack::Members.new(members).record_mode(@want)
        info "stack rooted at #{cyan(root)} is now #{green(@want)}"
        follow_upstream! if @want == "github"
        Github::Lineup.new(members, members.map { topology.parent_of(it) }).register! if @want == "github" && was != "github"
        nil
      end

      def follow_upstream!
        if Stack::TrunkRefs.follow_upstream!
          info "set stack.trunkUpstream to true, so github stacks follow the trunk GitHub merges into " \
               "(this applies to every stack in the repository)"
        elsif !Stack::TrunkRefs.upstream_enabled?
          warning "stack.trunkUpstream is false, so this stack restacks onto the local trunk, " \
                  "not the one GitHub merges into; unset it to follow the remote"
        end
        nil
      end

      def refuse_github!(root, members, topology)
        fork = members.find { topology.children_of(it).length > 1 }
        unless fork.nil?
          raise Error, "'#{fork}' has #{topology.children_of(fork).join(", ")} on it; a github stack must be linear"
        end

        topology.refuse_github_base!(root)
        raise Error, "no remote to push '#{root}' to; add one with 'git remote add <name> <url>'" if Stack::Push.remote_for(root).empty?

        Github.require_cli!
        nil
      end
    end
  end
end
