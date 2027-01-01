# frozen_string_literal: true

module GitStack
  # github mode talks to GitHub through `gh api`, never over HTTP itself: gh
  # brings TLS, auth and the repository's owner/name (`{owner}/{repo}`), and
  # `--jq` hands back the one value needed, so no JSON is parsed here.
  class Github
    REPO = "repos/{owner}/{repo}"

    class << self
      # `gh api <args>`'s trimmed stdout. Dies with gh's own reason when it fails: a
      # half-made GitHub stack is reported, not papered over.
      def api(args)
        # stderr apart from the answer, not `2>&1`: gh prints hints there beside a
        # success, and the answer goes into the next command line. Shown only on
        # failure, when it holds the reason.
        out = `err=$(mktemp) || exit 1; #{Git.sh(command)} api #{args} 2>"$err"; rc=$?; [ $rc = 0 ] || cat "$err"; rm -f "$err"; exit $rc`
        return out.strip if $? == 0

        lines = Rows.unpack(out)
        reasons = lines.select { it.start_with?("gh: ") }
        reasons = lines if reasons.empty?
        Output.die("gh api failed: #{reasons.empty? ? args : reasons.last.strip}")
        ""
      end

      # The account or organization the repository belongs to.
      def owner = api("#{REPO} --jq .owner.login")

      # The open pull request whose head is `branch`, as "<number>\t<base>", or "".
      def open_pr(owner, branch)
        out = api("-X GET #{REPO}/pulls -f #{Git.sh("head=#{owner}:#{branch}")} -f state=open " \
                  "--jq #{Git.sh(".[] | \"\\(.number)\\t\\(.base.ref)\"")}")
        lines = Rows.unpack(out)
        lines.first || ""
      end

      # The number of `branch`'s open pull request, opening one onto `parent` when
      # there is none and retargeting one based elsewhere: a GitHub stack needs each
      # pull request based on the head of the one below. `range` is as in
      # `pr_fill_title`.
      def pr!(owner, branch, parent, range)
        found = open_pr(owner, branch)
        if found.empty?
          number = api("-X POST #{REPO}/pulls -f #{Git.sh("head=#{branch}")} -f #{Git.sh("base=#{parent}")} " \
                       "-f #{Git.sh("title=#{pr_fill_title(branch, range)}")} -f #{Git.sh("body=#{pr_fill_body(range)}")} --jq .number")
          Output.info "opened ##{number} for #{Output.cyan(branch)} onto #{Output.cyan(parent)}"
          return number
        end

        number = Rows.head(found)
        if Rows.tail(found) != parent
          api("-X PATCH #{REPO}/pulls/#{number} -f #{Git.sh("base=#{parent}")} --jq .number")
          Output.info "retargeted ##{number} (#{Output.cyan(branch)}) onto #{Output.cyan(parent)}"
        end
        number
      end

      # Make `numbers` -- this stack's pull requests, bottom first -- one GitHub
      # stack: create it, or extend the one the bottom pull request is in.
      #
      # A GitHub stack that is not a prefix of this one (a pull request added or
      # removed on github.com) is warned about and left alone: the local stack is
      # the source of truth, but rewriting GitHub's would undo someone's change
      # there. A single pull request needs no stack.
      def stack!(numbers)
        stack = api("#{REPO}/pulls/#{numbers.first} --jq #{Git.sh(".stack.number // empty")}")
        if stack.empty?
          return if numbers.length < 2

          fields = numbers.map { " -F #{Git.sh("pull_requests[]=#{it}")}" }.join
          stack = api("-X POST #{REPO}/stacks#{fields} --jq .number")
          Output.info "created GitHub stack ##{stack}: #{pr_list(numbers)}"
          return
        end

        have = Rows.unpack(api("#{REPO}/stacks/#{stack} " \
                               "--jq #{Git.sh(".pull_requests[] | select(.state == \"open\") | .number")}"))
        return if have == numbers

        if have.length < numbers.length && numbers.first(have.length) == have
          rest = numbers[have.length..]
          fields = rest.map { " -F #{Git.sh("pull_requests[]=#{it}")}" }.join
          api("-X POST #{REPO}/stacks/#{stack}/add#{fields} --jq .number")
          Output.info "added #{pr_list(rest)} to GitHub stack ##{stack}"
          return
        end

        Output.info "warning: GitHub stack ##{stack} holds #{pr_list(have)}, but this stack is #{pr_list(numbers)}; " \
                    "leaving it as it is -- fix it on github.com, or run '#{PROG} mode local'"
        nil
      end

      # `branch`'s newest pull request of any state, as "<number>\t<state>\t<merged_at>"
      # (merged_at "" unless merged), or "".
      def last_pr(owner, branch)
        out = api("-X GET #{REPO}/pulls -f #{Git.sh("head=#{owner}:#{branch}")} -f state=all " \
                  "--jq #{Git.sh(".[] | \"\\(.number)\\t\\(.state)\\t\\(.merged_at // \"\")\"")}")
        lines = Rows.unpack(out)
        lines.first || ""
      end

      # Turn `stack.trunkUpstream` on for a stack just made github, so it follows the
      # trunk GitHub merges into rather than a local one nobody pulled. Written, not
      # implied, so it shows in `git config`; and repo-wide, as the setting is, which
      # the notice says. An explicit false is the user's choice and is only warned
      # about.
      def follow_trunk_upstream
        if Git.out("config --get stack.trunkUpstream").empty?
          Git::Config.set("stack.trunkUpstream", "true")
          Output.info "set stack.trunkUpstream to true, so github stacks follow the trunk GitHub merges into " \
                      "(this applies to every stack in the repository)"
        elsif !Stack::TrunkRefs.upstream_enabled?
          Output.info "warning: stack.trunkUpstream is false, so this stack restacks onto the local trunk, " \
                      "not the one GitHub merges into; unset it to follow the remote"
        end
        nil
      end

      # On switching a stack to github, gather the pull requests it already has into
      # one GitHub stack. Only the run from the bottom that has them counts: a GitHub
      # stack cannot skip a layer, and `submit` opens the rest.
      def register!(topology, members)
        login = owner
        found = members.map { open_pr(login, it) }
        count = found.index(&:empty?)
        count = found.length if count.nil?
        numbers = found.first(count).map { |row| Rows.head(row) }
        numbers.each_with_index do |number, i|
          parent = topology.parent_of(members[i])
          next if Rows.tail(found[i]) == parent

          api("-X PATCH #{REPO}/pulls/#{number} -f #{Git.sh("base=#{parent}")} --jq .number")
          Output.info "retargeted ##{number} (#{Output.cyan(members[i])}) onto #{Output.cyan(parent)}"
        end
        stack!(numbers) unless numbers.empty?
        left = members.length - count
        Output.info "#{left} branch(es) have no pull request yet; '#{PROG} submit' opens them" if left > 0
        nil
      end

      def require_cli!
        return if available?

        Output.die("github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'")
        nil
      end

      # Dies if stacking a new branch on `parent` would fork a github stack. GitHub's
      # stacks are linear, and a fork could not be mirrored there. `moving` is the
      # branch being placed, which may already sit on `parent`.
      def refuse_fork!(topology, parent, moving)
        return unless topology.tracked?(parent)

        others = topology.children_of(parent).reject { |child| child == moving }
        return if others.empty?
        return unless Stack::Config.sync_mode_of(parent) == "github"

        Output.die("'#{parent}' is in a github stack and already has '#{others.first}' on it; a github stack must stay linear")
        nil
      end

      private

      # A new pull request's title and body, by `gh pr create --fill`'s rule: one
      # commit gives its subject and body, several give the branch name and their
      # subjects. `range` is "<parent>..<branch>" as revs.
      def pr_fill_title(branch, range)
        subjects = Rows.unpack(Git.out("log --reverse --format=%s #{range}"))
        subjects.length == 1 ? subjects.first : branch
      end

      # A single commit's trailers (`Co-Authored-By:`, `Signed-off-by:`) are left out:
      # they credit the commit, and on a pull request they read as body text. Which
      # lines are trailers is git's call (`%(trailers)`), not a pattern here: git
      # counts only a last paragraph made of them, so a "Key: value" line elsewhere
      # stays.
      def pr_fill_body(range)
        subjects = Rows.unpack(Git.out("log --reverse --format=%s #{range}"))
        return subjects.map { "- #{it}" }.join("\n") if subjects.length != 1

        body = Git.out("log -1 --format=%b #{range}")
        trailers = Rows.unpack(Git.out("log -1 #{Git.sh("--format=%(trailers:only,unfold)")} #{range}"))
        return body if trailers.empty?

        paragraphs = body.split("\n\n")
        last = Rows.unpack(paragraphs.last)
        return body unless last.all? { trailers.include?(it.strip) }

        paragraphs[0...-1].join("\n\n").strip
      end

      def pr_list(numbers) = numbers.map { "##{it}" }.join(", ")

      # The command run as `gh`: GIT_STACK_GH when set, for the tests' stand-in.
      def command
        gh = ENV["GIT_STACK_GH"] || ""
        gh.empty? ? "gh" : gh
      end

      def available?
        system("#{Git.sh(command)} --version >/dev/null 2>&1")
        $? == 0
      end
    end
  end
end
