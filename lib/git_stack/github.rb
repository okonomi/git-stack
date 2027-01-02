# frozen_string_literal: true

module GitStack
  # github mode talks to GitHub through `gh api`, never over HTTP itself: gh
  # brings TLS, auth and the repository's owner/name (`{owner}/{repo}`), and
  # `--jq` hands back the one value needed, so no JSON is parsed here.
  class Github
    REPO = "repos/{owner}/{repo}"

    @owner = ""

    class << self
      def owner
        @owner = api("#{REPO} --jq .owner.login") if @owner.empty?
        @owner || ""
      end

      # The open pull request whose head is `branch`.
      def open_pr(owner, branch)
        out = api("-X GET #{REPO}/pulls -f #{Git.sh("head=#{owner}:#{branch}")} -f state=open " \
                  "--jq #{Git.sh(".[] | \"\\(.number)\\t\\(.base.ref)\\t\\(.stack.number // \"\")\"")}")
        rows = Rows.unpack(out)
        row = rows.first || ""
        PullRequest.new(Rows.field(row, 0), Rows.field(row, 1), Rows.field(row, 2))
      end

      # Open a pull request for `branch` onto `parent`, and return its number.
      # `parent_ref` is the ref its commits are counted from.
      def create_pr!(branch, parent, parent_ref)
        subjects = Git::Commits.subjects(Git::Branches.ref(branch), parent_ref)
        number = api("-X POST #{REPO}/pulls -f #{Git.sh("head=#{branch}")} -f #{Git.sh("base=#{parent}")} " \
                     "-f #{Git.sh("title=#{pr_fill_title(branch, subjects)}")} -f #{Git.sh("body=#{pr_fill_body(branch, subjects)}")} --jq .number")
        Output.info "opened ##{number} for #{Color.cyan(branch)} onto #{Color.cyan(parent)}"
        number
      end

      # GitHub refuses for one that is in a stack.
      def retarget!(number, branch, parent)
        api("-X PATCH #{REPO}/pulls/#{number} -f #{Git.sh("base=#{parent}")} --jq .number")
        Output.info "retargeted ##{number} (#{Color.cyan(branch)}) onto #{Color.cyan(parent)}"
        nil
      end

      def contents_of(stack)
        rows = Rows.unpack(api("#{REPO}/stacks/#{stack} " \
                               "--jq #{Git.sh(".pull_requests[] | select(.merged_at == null) | \"\\(.number)\\t\\(.state)\\t\\(.head.ref)\"")}"))
        open = rows.select { Rows.field(it, 1) == "open" }
        StackContents.new(rows.map { Rows.field(it, 0) }, open.map { Rows.field(it, 0) }, open.map { Rows.field(it, 2) })
      end

      # Make one stack of the pull requests `numbers`, bottom first, and return its number.
      def create_stack!(numbers) = api("-X POST #{REPO}/stacks#{stack_fields(numbers)} --jq .number")

      def extend_stack!(stack, numbers)
        api("-X POST #{REPO}/stacks/#{stack}/add#{stack_fields(numbers)} --jq .number")
      end

      # Take the unmerged pull requests out of `stack`. They stay open. Raises when GitHub
      # keeps any, as it does one that is queued to be merged.
      def take_apart!(stack)
        left = Rows.unpack(api("-X POST #{REPO}/stacks/#{stack}/unstack " \
                               "--jq #{Git.sh(".pull_requests[]? | select(.merged_at == null) | .number")}"))
        return if left.empty?

        raise Error, "GitHub keeps ##{left.join(", #")} in stack ##{stack}; if it is about to be merged, run '#{PROG} sync' after that"
      end

      # The number of `branch`'s newest pull request, if that one was merged, or "".
      def merged_pr(owner, branch)
        row = newest_pr(owner, branch)
        Rows.field(row, 2).empty? ? "" : Rows.field(row, 0)
      end

      # A branch with commits since the merge may get another pull request.
      def refuse_merged!(owner, branch)
        row = newest_pr(owner, branch)
        return if Rows.field(row, 2).empty? || Rows.field(row, 3) != Git::Branches.tip_of(branch)

        raise Error, "'#{branch}': ##{Rows.field(row, 0)} is merged already; run '#{PROG} sync' to take that in"
      end

      # Ask for the pull request to be merged while its head is still `sha`, and return
      # GitHub's word for how far that is. Raises when it refuses.
      def merge!(number, sha)
        out = api("-X PUT #{REPO}/pulls/#{number}/merge-async -f #{Git.sh("sha=#{sha}")} " \
                  "--jq #{Git.sh(".status + \"\\t\" + (.details.message // \"\")")}")
        status = Rows.field(out, 0)
        raise Error, "GitHub refused to merge ##{number}: #{Rows.field(out, 1)}" if status == "failed"

        status
      end

      def require_cli!
        return if available?

        raise Error, "github mode needs the GitHub CLI; install gh (https://cli.github.com) and run 'gh auth login'"
      end

      private

      # `gh api <args>`'s trimmed stdout. Raises gh's own reason when it fails.
      def api(args)
        # stderr kept apart: gh prints hints there on success too, and the answer goes
        # into the next command line.
        out = `err=$(mktemp) || exit 1; #{gh("api #{args}")} 2>"$err"; rc=$?; [ $rc = 0 ] || cat "$err"; rm -f "$err"; exit $rc`
        return out.strip if $? == 0

        lines = Rows.unpack(out)
        reasons = lines.select { it.start_with?("gh: ") }
        reasons = lines if reasons.empty?
        raise Error, "gh api failed: #{reasons.empty? ? args : reasons.last.strip}"
      end

      # "<number>\t<state>\t<merged at>\t<head SHA>" of `branch`'s newest pull request, or
      # "".
      def newest_pr(owner, branch)
        out = api("-X GET #{REPO}/pulls -f #{Git.sh("head=#{owner}:#{branch}")} -f state=all " \
                  "--jq #{Git.sh(".[] | \"\\(.number)\\t\\(.state)\\t\\(.merged_at // \"\")\\t\\(.head.sha)\"")}")
        rows = Rows.unpack(out)
        rows.first || ""
      end

      # By `gh pr create --fill`'s rule: one commit gives its subject and body, several
      # give the branch name and their subjects.
      def pr_fill_title(branch, subjects) = subjects.length == 1 ? subjects.first : branch

      # A single commit's trailers are left out: they credit the commit, and would read
      # as body text here.
      def pr_fill_body(branch, subjects)
        return subjects.map { "- #{it}" }.join("\n") if subjects.length != 1

        body = Git::Commits.body(Git::Branches.ref(branch))
        trailers = Git::Commits.trailers(Git::Branches.ref(branch))
        return body if trailers.empty?

        paragraphs = body.split("\n\n")
        last = Rows.unpack(paragraphs.last)
        return body unless last.all? { trailers.include?(it.strip) }

        paragraphs[0...-1].join("\n\n").strip
      end

      def stack_fields(numbers) = numbers.map { " -F #{Git.sh("pull_requests[]=#{it}")}" }.join

      # The command run as `gh`: GIT_STACK_GH when set, for the tests' stand-in.
      def command
        gh = ENV["GIT_STACK_GH"] || ""
        gh.empty? ? "gh" : gh
      end

      # `gh <args>` to put in a shell line, as `Git.command` does for git.
      def gh(args)
        Output.debug("#{command} #{args}")
        "#{Git.sh(command)} #{args}"
      end

      def available?
        system("#{gh("--version")} >/dev/null 2>&1")
        $? == 0
      end
    end
  end
end
