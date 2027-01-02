# frozen_string_literal: true

module GitStack
  module Commands
    # Ask GitHub to merge the current branch's pull request and every one below it, then
    # return at once: `sync` takes in the result.
    #
    # The head SHA is passed along, so GitHub merges what was reviewed and not a push
    # made since.
    class Merge < Command
      def run
        branch = Git::Head.branch
        path = github_path_to(branch)
        refuse_unpushed!(path)

        pr = Github.open_pr(Github.owner, branch)
        raise Error, "'#{branch}' has no open pull request; run '#{PROG} submit' first" if pr.missing?

        status = Github.merge!(pr.number, Stack::Branch.new(branch).pushed)

        below = path.length > 1 ? " with the #{path.length - 1} below it" : ""
        info "asked GitHub to merge ##{pr.number} (#{cyan(branch)})#{below}: #{status}"
        info "it merges in the background; run '#{PROG} sync' to take in the result"
        nil
      end

      private

      # The branches from the stack's root up to `branch`. Dies unless `branch` is in a
      # github stack.
      def github_path_to(branch)
        topology = Stack::Repository.load_topology(Stack::Trunks.load)
        raise Error, "'#{branch}' is not in a stack; check out a branch of a github stack to merge" unless topology.tracked?(branch)

        root = topology.stack_root(branch)
        unless Stack::Branch.new(root).github?
          raise Error, "'#{PROG} merge' needs a github stack; merge on your hosting service, then run '#{PROG} sync'"
        end

        Github.require_cli!

        path = topology.order_branches(root)
        path[0..path.index(branch).to_i]
      end

      def refuse_unpushed!(path)
        path.each do |name|
          tip = Git::Branches.tip_of(name)
          raise Error, "'#{name}' has commits git-stack has not pushed; run '#{PROG} submit' first" unless tip == Stack::Branch.new(name).pushed
        end
        nil
      end
    end
  end
end
