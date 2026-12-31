# frozen_string_literal: true

module GitStack
  # The base for `git rebase --onto <parent> <base> <branch>`, or "" to plain-rebase
  # onto `parent`.
  #
  # The recorded stackBase is kept only while it is a commit in `branch`'s history
  # above the merge-base -- the squash-merged-parent case `--onto` exists for. A
  # base below the merge-base is not used: after a manual rebase or pull, the
  # commits in between are already in `parent` and would conflict.
  #
  # "" stands in for the merge-base, because `--onto <parent> <merge-base>` makes
  # the merge-base the upstream and turns off git's patch-id skip: the old copies
  # of a parent rebased outside git-stack are then re-applied and conflict.
  #
  # `onto` is the parent's full ref (see `TrunkRefs#ref_of`).
  def self.resolve_stack_base(branch, onto)
    base = StackConfig.base_of(branch)
    if base.empty?
      Output.info "'#{branch}': no recorded stack base; rebasing onto '#{Branches.label(onto)}'"
      return ""
    end
    unless Git.ok?("rev-parse --verify --quiet #{Git.sh(base)}^{commit}") &&
           Git.ok?("merge-base --is-ancestor #{Git.sh(base)} #{Branches.ref(branch)}")
      Output.info "'#{branch}': stack base #{base} is not in its history; rebasing onto '#{Branches.label(onto)}'"
      return ""
    end
    mb = onto.empty? ? "" : Git.out("merge-base #{Branches.ref(branch)} #{Git.sh(onto)}")
    return "" if !mb.empty? && Git.ok?("merge-base --is-ancestor #{Git.sh(base)} #{Git.sh(mb)}")
    base
  end

  # " in worktree '<path>'" for a branch another worktree holds, else "".
  def self.worktree_suffix(wt)
    wt.empty? ? "" : " in worktree '#{wt}'"
  end

  # `git` options that run a command where `branch` is checked out: nothing here,
  # `-C <wt>` in another worktree.
  def self.worktree_at(wt)
    wt.empty? ? "" : "-C #{Git.sh(wt)} "
  end

  # Replay `branch`'s own commits onto `parent`, or die with the recovery command.
  # `verb` is the command to re-run after resolving a conflict. `wt` is the other
  # worktree holding `branch`, or "". `onto` is the parent's full ref (see
  # `TrunkRefs#ref_of`). `home` is the branch the command was run from, or "".
  def self.replay_onto!(branch, onto, verb, wt, home)
    parent = Branches.label(onto)
    Output.info "restacking #{Output.cyan(branch)} onto #{Output.cyan(parent)}#{worktree_suffix(wt)}"
    base = resolve_stack_base(branch, onto)
    at = worktree_at(wt)
    # The rev is qualified; the trailing branch stays bare because git checks it out
    # (see `Branches.ref`). In another worktree it is already checked out, and naming
    # it is what git refuses.
    target = wt.empty? ? " #{Git.sh(branch)}" : ""
    if base.empty?
      err = Git.error("#{at}rebase --quiet #{Git.sh(onto)}#{target}")
    else
      err = Git.error("#{at}rebase --quiet --onto #{Git.sh(onto)} #{Git.sh(base)}#{target}")
    end
    return nil if err.empty?

    # Read from the index, not from git's message, which is translated. Before any
    # abort, which clears it.
    conflicted = !Git.out("#{at}diff --name-only --diff-filter=U").empty?
    if conflicted && wt.empty?
      # Left stopped: the graph is worked out afresh on every run, so once the user
      # continues the rebase, the same command picks up from there.
      back = home.empty? || home == branch ? "" : "git checkout #{home} && "
      Output.die("conflict while rebasing '#{branch}' onto '#{parent}'; the rebase is stopped there.\n" \
                 "Resolve the files 'git status' lists and 'git add' them, then:\n" \
                 "    git rebase --continue\n" \
                 "    #{back}#{PROG} #{verb}\n" \
                 "Or put '#{branch}' back with 'git rebase --abort'.")
    end

    Git.ok?("#{at}rebase --abort")
    # The walk, and the abort, leave HEAD on a branch the user did not ask for.
    Git.ok?("checkout #{Git.sh(home)}") unless home.empty?
    unless conflicted
      Output.die("could not rebase '#{branch}' onto '#{parent}'#{worktree_suffix(wt)}; it is where it was. #{Git.says(err)}\n" \
                 "Deal with that, then re-run '#{PROG} #{verb}'.")
    end
    # Not left stopped in another worktree: whoever works there did not ask for it.
    recover = base.empty? ? "git rebase #{parent}" : "git rebase --onto #{parent} #{base}"
    Output.die("conflict while rebasing '#{branch}' onto '#{parent}'#{worktree_suffix(wt)}.\n" \
               "Resolve it manually with:\n" \
               "    cd #{Git.sh(wt)} && #{recover}\n" \
               "then re-run '#{PROG} #{verb}'.")
    nil
  end

  # Move `branch`, which has no commits of its own, up to `parent`'s tip.
  def self.fast_forward!(branch, onto, wt)
    parent = Branches.label(onto)
    Output.info "fast-forwarding #{Output.cyan(branch)} to #{Output.cyan(parent)}#{worktree_suffix(wt)}"
    # `checkout` names a branch, `merge` takes a rev (see `Branches.ref`).
    merge = "merge --ff-only #{Git.sh(onto)}"
    err = wt.empty? ? Git.error("checkout #{Git.sh(branch)}") : ""
    err = Git.error("#{worktree_at(wt)}#{merge}") if err.empty?
    Output.die("failed to fast-forward '#{branch}' to '#{parent}'#{worktree_suffix(wt)}. #{Git.says(err)}") unless err.empty?
    nil
  end
end
