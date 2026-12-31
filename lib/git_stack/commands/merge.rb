# frozen_string_literal: true

module GitStack
  module Commands
    # Ask GitHub to merge the current branch's pull request -- and, as GitHub merges
    # a stack, every one below it -- then return at once (ADR 0001 D5). The merge
    # runs on GitHub's side; `sync` takes in the result.
    #
    # Every branch up to here must be exactly what git-stack pushed, and the head
    # SHA is passed along, so GitHub merges what was reviewed and not a push made
    # since.
    class Merge < Command
      def run
        branch = GitStack.current_branch
        path = github_path_to(branch)
        refuse_unpushed!(path)

        pr = GitStack.gh_open_pr(GitStack.gh_api("#{GH_REPO} --jq .owner.login"), branch)
        die("'#{branch}' has no open pull request; run '#{PROG} submit' first") if pr.empty?
        number = GitStack.tab_head(pr)
        status = ask_to_merge!(number, branch)

        below = path.length > 1 ? " with the #{path.length - 1} below it" : ""
        info "asked GitHub to merge ##{number} (#{cyan(branch)})#{below}: #{status}"
        info "it merges in the background; run '#{PROG} sync' to take in the result"
        nil
      end

      private

      # The branches from the stack's root up to `branch`. Dies unless `branch` is in a
      # github stack.
      def github_path_to(branch)
        topology = StackRepository.load_topology(GitStack.trunk_branches)
        die("'#{branch}' is not in a stack; check out a branch of a github stack to merge") unless topology.tracked?(branch)
        root = topology.stack_root(branch)
        unless GitStack.sync_mode_of(root) == "github"
          die("'#{PROG} merge' needs a github stack; merge on your hosting service, then run '#{PROG} sync'")
        end
        die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'") unless GitStack.gh_available?

        path = topology.order_branches(root)
        path[0..path.index(branch).to_i]
      end

      def refuse_unpushed!(path)
        path.each do |name|
          tip = GitStack.git_out("rev-parse #{GitStack.branch_ref(name)}")
          die("'#{name}' has commits git-stack has not pushed; run '#{PROG} submit' first") unless tip == GitStack.get_pushed(name)
        end
        nil
      end

      # Returns the status GitHub answers with.
      def ask_to_merge!(number, branch)
        out = GitStack.gh_api("-X PUT #{GH_REPO}/pulls/#{number}/merge-async -f #{GitStack.sh("sha=#{GitStack.get_pushed(branch)}")} " \
                              "--jq #{GitStack.sh(".status + \"\\t\" + (.details.message // \"\")")}")
        status = GitStack.tab_field(out, 0)
        die("GitHub refused to merge ##{number}: #{GitStack.tab_field(out, 1)}") if status == "failed"
        status
      end
    end
  end
end
