# frozen_string_literal: true

module GitStack
  # Running git. Every git command goes through here but `Push.run`'s push, which
  # needs both the output and the status.
  #
  # Need the output: `out`, or `out!` where a failure must stop the run. Need only
  # success: `ok?`, or `run` when git's own messages should reach the user (only
  # `Head.checkout!`, for "Switched to branch"). Need git's reason: `error`.
  class Git
    # Quote a single argument for a shell command.
    def self.sh(arg)
      "'" + arg.to_s.gsub("'") { "'\\''" } + "'"
    end

    # The status is read as `$? == 0` on its own line: Spinel drops the boolean when a
    # bare `system` is the method's last expression.
    def self.ok?(subcmd)
      system("git #{subcmd} >/dev/null 2>&1")
      $? == 0
    end

    # The trimmed stdout of `git <subcmd>`, or "" on failure.
    def self.out(subcmd)
      `git #{subcmd} 2>/dev/null`.strip
    end

    # `out`, but dying instead of answering when git fails: for the branch list, which
    # every traversal trusts. A partial or empty list is a wrong answer, not a smaller
    # one: each branch it misses reads as deleted, and `sync` would reparent healthy
    # branches onto trunk.
    #
    # Not for `git config --get-regexp`, whose non-zero exit also means "nothing
    # matched": the two cannot be told apart, as only `$? == 0` reads the same under
    # CRuby and Spinel.
    def self.out!(subcmd)
      out = `git #{subcmd} 2>/dev/null`
      Output.die("scan failed: git #{subcmd}") unless $? == 0
      out.strip
    end

    # `git <subcmd>`'s own words when it fails, or "" on success. Never "" on
    # failure: a caller tells the two apart by it.
    #
    # `GIT_ADVICE=0` leaves out git's hints, which `says` cannot tell by their
    # "hint:" once git translates it.
    def self.error(subcmd)
      err = `GIT_ADVICE=0 git #{subcmd} 2>&1 >/dev/null`
      return "" if $? == 0

      err.strip.empty? ? "git #{subcmd} failed" : err.strip
    end

    # `err` from `error`, indented under a message of ours. git's hints name git
    # commands that would sidestep the stack, so they are left out -- here for a git too
    # old to know `GIT_ADVICE`.
    def self.says(err)
      lines = Rows.unpack(err).reject { |line| line.start_with?("hint:") }
      "git says:\n#{lines.map { |line| "    #{line}" }.join("\n")}"
    end

    def self.run(subcmd)
      system("git #{subcmd}")
      $? == 0
    end

    # Whether `commit` is `of` or one of its ancestors. Both are quoted already, as
    # `Branches.ref` answers.
    def self.ancestor?(commit, of)
      ok?("merge-base --is-ancestor #{commit} #{of}")
    end

    # How often a config write retries a lock another git holds, and the pause
    # between tries. Not left to git: a held config lock fails at once, with no
    # timeout setting like refs' `core.filesRefLockTimeout`, so two worktrees
    # restacking together would fail whichever wrote second.
    CONFIG_LOCK_TRIES = 20
    CONFIG_LOCK_PAUSE = 0.05

    # Every config write goes through here; reads stay on `out`. False for any
    # failure but the lock -- an unset of an absent key is one, and callers ignore it.
    #
    # A lock still held after every try is a leftover from a killed git, which
    # waiting cannot fix. It is never removed here: it may yet belong to a live
    # write. Nor is `core.lockfilePid` asked for its owner: git writes no PID file
    # for the config lock.
    #
    # The failure is told apart by git's message, hence `LC_ALL=C`: the exit status
    # is only `$? == 0` under Spinel (see `ok?`), and the message is translated.
    def self.config_write(args)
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
      lock = "#{out("rev-parse --path-format=absolute --git-common-dir")}/config.lock"
      Output.die("git config is locked by '#{lock}'.\n" \
                 "If no git command is running, a killed one left it behind; remove it and re-run.")
      false
    end

    def self.require_repo
      Output.die("not a git repository") unless ok?("rev-parse --git-dir")
    end
  end
end
