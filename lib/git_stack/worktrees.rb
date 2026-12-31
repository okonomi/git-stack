# frozen_string_literal: true

module GitStack
  # git refuses to check out, or to rebase by name, a branch another worktree
  # holds. Such a branch is rewritten from inside its worktree (`git -C <path>`),
  # which needs no checkout at all.

  # Which branches other worktrees hold, as of when it was loaded.
  class Worktrees
    # `here` is the current worktree's branch, left out because the usual
    # checkout-and-rebase handles it.
    def self.load(here)
      new(other_checkouts(here))
    end

    # branch -> worktree path. A method of its own because a `{}` filled and passed
    # to `new` in one body widens to untyped under Spinel.
    #
    # Not keyed by path: `worktree list` answers the resolved path, which need not
    # match the one this process was started in (a symlinked /tmp).
    def self.other_checkouts(here)
      held = {}
      path = ""
      Rows.unpack(Git.out("worktree list --porcelain")).each do |line|
        if line.start_with?("worktree ")
          path = line.delete_prefix("worktree ")
        else
          name = GitStack.worktree_line_branch(line, path)
          held[name] = path unless name.empty? || name == here
        end
      end
      held
    end

    def initialize(held)
      @held = held
      nil
    end

    # The path of the other worktree holding `branch`, or "" when it is free to
    # check out here.
    def holder_of(branch)
      path = @held[branch]
      path.nil? ? "" : path
    end
  end

  # The branch a `worktree list --porcelain` line says `path` holds, or "".
  #
  # A worktree mid-rebase lists as `detached`, yet git still refuses the branch
  # being rebased, so that one is read from the rebase's own `head-name`.
  def self.worktree_line_branch(line, path)
    return line.delete_prefix("branch refs/heads/") if line.start_with?("branch refs/heads/")
    return "" unless line == "detached"

    head = worktree_file(path, "rebase-merge/head-name")
    head = worktree_file(path, "rebase-apply/head-name") if head.empty?
    head.start_with?("refs/heads/") ? head.delete_prefix("refs/heads/") : ""
  end

  # The contents of `name` in `path`'s git dir, or "" when it is absent.
  #
  # `cat`, not `File.read`: Spinel's subset has no File.
  def self.worktree_file(path, name)
    file = worktree_git_path(path, name)
    return "" if file.empty?

    `cat #{Git.sh(file)} 2>/dev/null`.strip
  end

  # `name` resolved in `path`'s own git dir, where a linked worktree keeps its
  # rebase and merge state -- not under `<path>/.git`, which is a file there.
  def self.worktree_git_path(path, name)
    Git.out("-C #{Git.sh(path)} rev-parse --path-format=absolute --git-path #{Git.sh(name)}")
  end

  # The state files of an operation git leaves half-done in a worktree, as
  # "<file>\t<what to call it>".
  IN_PROGRESS_MARKERS = [
    "rebase-merge\ta rebase",
    "rebase-apply\ta rebase",
    "MERGE_HEAD\ta merge",
    "CHERRY_PICK_HEAD\ta cherry-pick",
    "REVERT_HEAD\ta revert"
  ].freeze

  def self.worktree_path_exists?(path, name)
    file = worktree_git_path(path, name)
    return false if file.empty?

    system("test -e #{Git.sh(file)}")
    $? == 0
  end

  # Why the worktree at `path` cannot take a rebase now, or "" when it can.
  #
  # Only tracked changes count, as they do for git's own rebase: an untracked file
  # is carried across unless the rebase would overwrite it, and then it fails like
  # a conflict and is aborted.
  #
  # `--no-optional-locks`: a plain `status` refreshes that worktree's index, and
  # would race whatever the user is running there.
  def self.worktree_busy_reason(path)
    return "is missing (see 'git worktree prune')" unless Git.ok?("-C #{Git.sh(path)} rev-parse --git-dir")

    marker = IN_PROGRESS_MARKERS.find { |row| worktree_path_exists?(path, Rows.head(row)) }
    return "has #{Rows.tail(marker)} in progress" unless marker.nil?

    dirty = Git.out("--no-optional-locks -C #{Git.sh(path)} status --porcelain --untracked-files=no")
    return "has uncommitted changes" unless dirty.empty?

    ""
  end
end
