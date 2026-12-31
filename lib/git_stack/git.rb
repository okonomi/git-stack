# frozen_string_literal: true

module GitStack
  # Quote a single argument for a shell command.
  def self.sh(arg)
    "'" + arg.to_s.gsub("'") { "'\\''" } + "'"
  end

  # A branch name as an unambiguous rev, shell-quoted. Git resolves `refs/tags/`
  # before `refs/heads/`, so wherever git reads a bare name as a rev, a same-named
  # tag wins -- `restack` once replayed a stack onto the tag's commit (#96).
  #
  # Not for an argument that names a branch to check out or update (`checkout`,
  # `checkout -b`, `branch -D`, `rebase`'s trailing branch). Those already prefer
  # `refs/heads/`, and `git rebase <upstream> refs/heads/<branch>` detaches HEAD and
  # leaves the branch where it was. Each such site says so where it sits.
  #
  # Only the name is quoted: `refs/heads/` has no shell metacharacters.
  def self.branch_ref(name)
    "refs/heads/#{sh(name)}"
  end

  # Every git call goes through one of these three. Need the output: `git_out`.
  # Need only success: `git_ok`, or `git_run` when git's own messages should reach
  # the user (only `checkout!`, for "Switched to branch").
  #
  # The status is read as `$? == 0` on its own line: Spinel drops the boolean when a
  # bare `system` is the method's last expression.
  def self.git_ok(subcmd)
    system("git #{subcmd} >/dev/null 2>&1")
    $? == 0
  end

  # The trimmed stdout of `git <subcmd>`, or "" on failure.
  def self.git_out(subcmd)
    `git #{subcmd} 2>/dev/null`.strip
  end

  # `git <subcmd>`'s own words when it fails, or "" on success. Never "" on
  # failure: a caller tells the two apart by it.
  #
  # `GIT_ADVICE=0` leaves out git's hints, which `git_says` cannot tell by their
  # "hint:" once git translates it.
  def self.git_error(subcmd)
    err = `GIT_ADVICE=0 git #{subcmd} 2>&1 >/dev/null`
    return "" if $? == 0

    err.strip.empty? ? "git #{subcmd} failed" : err.strip
  end

  # `err` from `git_error`, indented under a message of ours. git's hints name git
  # commands that would sidestep the stack, so they are left out -- here for a git too
  # old to know `GIT_ADVICE`.
  def self.git_says(err)
    lines = Rows.unpack(err).reject { |line| line.start_with?("hint:") }
    "git says:\n#{lines.map { |line| "    #{line}" }.join("\n")}"
  end

  def self.git_run(subcmd)
    system("git #{subcmd}")
    $? == 0
  end

  # `git_out` for the two scans every traversal trusts -- the branch list and the
  # stack config -- dying instead of answering when git fails. A partial or empty
  # scan is a wrong answer, not a smaller one: each branch it misses reads as
  # deleted, and `sync` would reparent healthy branches onto trunk.
  #
  # `empty_ok` is for `git config --get-regexp`, whose non-zero exit also means
  # "nothing matched". Any non-zero counts as failure, not just 1: only `$? == 0`
  # reads the same under CRuby and Spinel.
  def self.git_scan(subcmd, empty_ok)
    out = `git #{subcmd} 2>/dev/null`
    Output.die("scan failed: git #{subcmd}") unless $? == 0 || empty_ok
    out.strip
  end

  # How often a config write retries a lock another git holds, and the pause
  # between tries. Not left to git: a held config lock fails at once, with no
  # timeout setting like refs' `core.filesRefLockTimeout`, so two worktrees
  # restacking together would fail whichever wrote second.
  CONFIG_LOCK_TRIES = 20
  CONFIG_LOCK_PAUSE = 0.05

  # Every config write goes through here; reads stay on `git_out`. False for any
  # failure but the lock -- an unset of an absent key is one, and callers ignore it.
  #
  # A lock still held after every try is a leftover from a killed git, which
  # waiting cannot fix. It is never removed here: it may yet belong to a live
  # write. Nor is `core.lockfilePid` asked for its owner: git writes no PID file
  # for the config lock.
  #
  # The failure is told apart by git's message, hence `LC_ALL=C`: the exit status
  # is only `$? == 0` under Spinel (see `git_ok`), and the message is translated.
  def self.git_config_write(args)
    tries = 0
    while tries < CONFIG_LOCK_TRIES
      sleep(CONFIG_LOCK_PAUSE) if tries > 0
      err = `LC_ALL=C git config #{args} 2>&1 >/dev/null`
      return true if $? == 0
      return false unless err.include?("could not lock config file")

      # Any other reason (a read-only `.git`, as under a sandbox) leaves no lock to
      # wait for, and naming one would send the user after a file that is not there.
      Output.die("cannot write git config: #{err.strip.delete_prefix("error: ")}") unless err.include?("File exists")

      tries += 1
    end
    lock = "#{git_out("rev-parse --path-format=absolute --git-common-dir")}/config.lock"
    Output.die("git config is locked by '#{lock}'.\n" \
               "If no git command is running, a killed one left it behind; remove it and re-run.")
    false
  end

  # A bare name, not `branch_ref`, which would detach HEAD (see there).
  def self.checkout!(branch)
    Output.die("failed to check out '#{branch}'") unless git_run("checkout #{sh(branch)}")
  end

  def self.require_repo
    Output.die("not a git repository") unless git_ok("rev-parse --git-dir")
  end

  # The current branch, or "" when detached.
  #
  # Strips `refs/heads/` itself rather than asking for `--short`, which stops
  # shortening once the name is ambiguous: a tag named after the branch makes it
  # answer `heads/<name>` (#93).
  #
  # Then resolved to the spelling git stores. On a case-insensitive filesystem
  # `git checkout Feat-A` succeeds against `feat-a` and records `Feat-A` in HEAD,
  # while every reader here compares refnames exactly (#106). `%(HEAD)` is no help:
  # git compares HEAD's stored string the same way.
  def self.current_branch_or_empty
    ref = git_out("symbolic-ref --quiet HEAD")
    return "" if ref.empty?

    name = ref.delete_prefix("refs/heads/")
    # HEAD outside `refs/heads/`: no branch to resolve, so returned whole, as
    # `--short` did.
    return name if name == ref

    # "" for an unborn branch, whose only spelling is HEAD's own.
    stored = stored_refname(name)
    stored.empty? ? name : stored
  end

  # The spelling git stores for `name`, matched case-insensitively, or "" when no
  # branch folds to it. Only for names git handed us (HEAD, `origin/HEAD`), which the
  # user cannot correct. A name the user typed must match exactly, or a typo in
  # `init Main` would be silently accepted (#101).
  #
  # Not `--ignore-case`: it folds ASCII only (`feat-Ä` misses `feat-ä`) and defeats
  # the ref-prefix optimisation. `String#downcase` folds Unicode, as the filesystem
  # did.
  #
  # Callers skip an empty `name`: the exact check on "" lists every branch, twice.
  def self.stored_refname(name)
    return name if branch_ref_exists?(name)

    folded = name.downcase
    stored = branch_names.find { |branch| branch.downcase == folded }
    stored.nil? ? "" : stored
  end

  def self.current_branch
    require_branch(current_branch_or_empty)
  end

  # `current_branch`'s guard, for a caller already holding HEAD -- reading it can
  # cost more than one `git` call, so it is read once (see `Commands::Drop`).
  def self.require_branch(head)
    return head unless head.empty?

    # A rebase detaches HEAD, so a re-run before the conflict is dealt with lands here.
    if worktree_path_exists?(".", "rebase-merge") || worktree_path_exists?(".", "rebase-apply")
      Output.die("a rebase is in progress; finish it with 'git rebase --continue' or drop it with 'git rebase --abort' first")
    end
    Output.die("you are in 'detached HEAD' state; check out a branch first")
    head
  end

  # True when git would refuse to create `name`. Deliberately loose: on a
  # case-insensitive filesystem `Main` is taken beside `main`, as git itself says.
  # Not called `branch_exists?`, because a name read back from config needs the
  # exact answer, `branch_ref_exists?` (#101).
  def self.branch_name_taken?(name)
    git_ok("show-ref --verify --quiet #{branch_ref(name)}")
  end

  # True when `name` is exactly a branch git has -- for a name read from config and
  # compared or written back as one (#101). One `git` call per name; for a whole
  # list use `existing_branches`.
  #
  # `for-each-ref`, not `show-ref --verify`, which inherits the filesystem's case
  # folding. Its pattern also matches one level down (`feat` finds `feat/sub`),
  # hence the exact-line test; git's D/F rule makes that line the only one when
  # present.
  def self.branch_ref_exists?(name)
    rows = git_out("for-each-ref --format='%(refname)' #{branch_ref(name)}")
    Rows.unpack(rows).include?("refs/heads/#{name}")
  end

  # [behind, ahead] of `branch` relative to `onto`, a full ref (see
  # `TrunkRefs#ref_of`).
  # The per-branch form, for `restack` and for `tree` on a git without the batched
  # atom (see scan_ahead_behind).
  def self.ahead_behind(onto, branch)
    out = git_out("rev-list --left-right --count #{sh(onto)}...#{branch_ref(branch)}")
    parts = out.split("\t")
    return [0, 0] if parts.length != 2

    [parts[0].to_i, parts[1].to_i]
  end
end
