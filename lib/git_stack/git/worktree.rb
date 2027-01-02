# frozen_string_literal: true

module GitStack
  class Git
    # The worktree found to hold a branch. Without a path none was found, and what it is
    # told to do is done in this one.
    #
    # Keeps the path only. How the worktree stands is asked each time, as someone may be
    # working in it.
    class Worktree
      # The state files of an operation git leaves half-done -> what to call it.
      IN_PROGRESS_MARKERS = {
        "rebase-merge" => "a rebase",
        "rebase-apply" => "a rebase",
        "MERGE_HEAD" => "a merge",
        "CHERRY_PICK_HEAD" => "a cherry-pick",
        "REVERT_HEAD" => "a revert"
      }.freeze
      private_constant :IN_PROGRESS_MARKERS

      attr_reader :path

      class << self
        # This one, by its path.
        def here = new(Git.out("rev-parse --show-toplevel"))
      end

      def initialize(path)
        @path = path
      end

      def found? = !@path.empty?

      # " in worktree '<path>'", or "" without a path.
      def suffix = found? ? " in worktree '#{@path}'" : ""

      # `git` options that run a command in it.
      def git_options = found? ? "-C #{Git.sh(@path)} " : ""

      # Move the branch checked out in it up to `ref`. Returns "" or git's reason.
      def fast_forward(ref) = Git.error("#{git_options}merge --ff-only --quiet #{Git.sh(ref.spec)}")

      # Move it to the commit `sha`, wherever that is. `--keep`, not `--hard`: it refuses
      # rather than discards a local change the move would touch.
      def reset(sha) = Git.error("#{git_options}reset --quiet --keep #{Git.sh(sha)}")

      # Whether it has uncommitted changes that would stop a rebase. Submodules are
      # ignored, as `git rebase` ignores them.
      #
      # None in a bare repository, where `status` fails. Its worktrees can be restacked
      # from there.
      def uncommitted?
        !Git.out_or_empty("--no-optional-locks #{git_options}status --porcelain --untracked-files=no --ignore-submodules").empty?
      end

      def rebasing? = state_file?("rebase-merge") || state_file?("rebase-apply")

      # The branch a rebase stopped in it is moving, or "".
      def rebased_branch
        return "" unless reachable?

        head = read("rebase-merge/head-name")
        head = read("rebase-apply/head-name") if head.empty?
        head.start_with?("refs/heads/") ? head.delete_prefix("refs/heads/") : ""
      end

      # Why it cannot take a rebase now, or "" when it can. Untracked files do not count,
      # as git's own rebase carries them across.
      #
      # `--no-optional-locks`: a plain `status` refreshes the worktree's index, and would
      # race whatever the user is running there.
      def busy_reason
        return "is missing (see 'git worktree prune')" unless reachable?

        file = IN_PROGRESS_MARKERS.keys.find { state_file?(it) }
        return "has #{IN_PROGRESS_MARKERS[file]} in progress" unless file.nil?

        dirty = Git.out("--no-optional-locks #{git_options}status --porcelain --untracked-files=no")
        return "has uncommitted changes" unless dirty.empty?

        ""
      end

      private

      # git goes on listing a worktree whose directory was deleted.
      def reachable? = Git.ok?("#{git_options}rev-parse --git-dir")

      def state_file?(name)
        file = git_path(name)
        return false if file.empty?

        system("test -e #{Git.sh(file)}")
        $? == 0
      end

      # The contents of `name` in its git dir, or "". `cat`, as Spinel's subset has no
      # File.
      def read(name)
        file = git_path(name)
        return "" if file.empty?

        `cat #{Git.sh(file)} 2>/dev/null`.strip
      end

      # Not `<path>/.git/<name>`: in a linked worktree `.git` is a file.
      def git_path(name)
        Git.out("#{git_options}rev-parse --path-format=absolute --git-path #{Git.sh(name)}")
      end
    end
  end
end
