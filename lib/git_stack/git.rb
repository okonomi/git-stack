# frozen_string_literal: true

module GitStack
  # Running git. Every git command goes through here but the two that need both the
  # output and the status: `Stack::Push.run`'s push, and the writes in `Config`.
  #
  # Need the output: `out`, or `out!` where a failure must stop the run. Need only
  # success: `ok?`, or `run` when git's own messages should reach the user (only
  # `Head.checkout!`, for "Switched to branch"). Need git's reason: `error`.
  class Git
    class << self
      # Quote a single argument for a shell command.
      def sh(arg) = "'#{arg.to_s.gsub("'") { "'\\''" }}'"

      # The status is read as `$? == 0` on its own line: Spinel drops the boolean when a
      # bare `system` is the method's last expression.
      def ok?(subcmd)
        system("git #{subcmd} >/dev/null 2>&1")
        $? == 0
      end

      # The trimmed stdout of `git <subcmd>`, or "" on failure.
      def out(subcmd)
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
      def out!(subcmd)
        out = `git #{subcmd} 2>/dev/null`
        Output.die("scan failed: git #{subcmd}") unless $? == 0
        out.strip
      end

      # `git <subcmd>`'s own words when it fails, or "" on success. Never "" on
      # failure: a caller tells the two apart by it.
      #
      # `GIT_ADVICE=0` leaves out git's hints, which `says` cannot tell by their
      # "hint:" once git translates it.
      def error(subcmd)
        err = `GIT_ADVICE=0 git #{subcmd} 2>&1 >/dev/null`
        return "" if $? == 0

        err.strip.empty? ? "git #{subcmd} failed" : err.strip
      end

      # `err` from `error`, indented under a message of ours. git's hints name git
      # commands that would sidestep the stack, so they are left out -- here for a git too
      # old to know `GIT_ADVICE`.
      def says(err)
        lines = Rows.unpack(err).reject { it.start_with?("hint:") }
        "git says:\n#{lines.map { "    #{it}" }.join("\n")}"
      end

      def run(subcmd)
        system("git #{subcmd}")
        $? == 0
      end

      # Whether `commit` is `of` or one of its ancestors. Both are quoted already, as
      # `Branches.ref` answers.
      def ancestor?(commit, of)
        ok?("merge-base --is-ancestor #{commit} #{of}")
      end

      def require_repo
        Output.die("not a git repository") unless ok?("rev-parse --git-dir")
      end
    end
  end
end
