# frozen_string_literal: true

module GitStack
  # Running git. Every git command goes through here but the two that need both the
  # output and the status: `Stack::Push.run`'s push, and the writes in `Config`.
  #
  # Need the output: `out`, or `out!` where a failure must stop the run, or `records!`
  # for values that may hold a newline. Need only
  # success: `ok?`, or `run` when git's own messages should reach the user (only
  # `Head.checkout!`, for "Switched to branch"). Need git's reason: `error`.
  class Git
    class << self
      # Quote a single argument for a shell command.
      def sh(arg) = "'#{arg.to_s.gsub("'") { "'\\''" }}'"

      # The status is read as `$? == 0` on its own line: Spinel drops the boolean when a
      # bare `system` is the method's last expression.
      def ok?(subcmd)
        Output.debug("git #{subcmd}")
        system("git #{subcmd} >/dev/null 2>&1")
        $? == 0
      end

      # The trimmed stdout of `git <subcmd>`, or "" on failure.
      def out(subcmd)
        Output.debug("git #{subcmd}")
        `git #{subcmd} 2>/dev/null`.strip
      end

      # The stdout of `git <subcmd>` given `lines` on stdin, unstripped, or "" on failure.
      def fed(subcmd, lines)
        input = "<<'EOF'\n#{lines.join("\n")}\nEOF\n"
        Output.debug("git #{subcmd} #{input}".chomp)
        `git #{subcmd} 2>/dev/null #{input}`
      end

      # `out`, but dying when git fails. For the branch list: a branch missing from it
      # reads as deleted, and `sync` would reparent healthy branches onto trunk.
      def out!(subcmd)
        Output.debug("git #{subcmd}")
        out = `git #{subcmd} 2>/dev/null`
        Output.die("scan failed: git #{subcmd}") unless $? == 0
        out.strip
      end

      # The NUL-terminated records a `git config` read prints, unstripped: one may end in
      # a blank value. Dies like `out!`, except on status 1, by which git says that
      # nothing matched.
      def records!(subcmd)
        Output.debug("git #{subcmd}")
        out = `git #{subcmd} 2>/dev/null; [ $? -le 1 ]`
        Output.die("scan failed: git #{subcmd}") unless $? == 0
        out.split("\0")
      end

      # `git <subcmd>`'s own words when it fails, never ""; or "" on success.
      # `GIT_ADVICE=0` leaves out git's hints, which `says` cannot recognise once git
      # translates them.
      def error(subcmd)
        Output.debug("git #{subcmd}")
        err = `GIT_ADVICE=0 git #{subcmd} 2>&1 >/dev/null`
        return "" if $? == 0

        err.strip.empty? ? "git #{subcmd} failed" : err.strip
      end

      # `err` from `error`, indented under a message of ours. Hints name git commands
      # that would sidestep the stack; a git too old to know `GIT_ADVICE` still prints
      # them.
      def says(err)
        lines = Rows.unpack(err).reject { it.start_with?("hint:") }
        "git says:\n#{lines.map { "    #{it}" }.join("\n")}"
      end

      def run(subcmd)
        Output.debug("git #{subcmd}")
        system("git #{subcmd}")
        $? == 0
      end

      # Whether `commit` is `of` or one of its ancestors. Both are quoted revs.
      def ancestor?(commit, of)
        ok?("merge-base --is-ancestor #{commit} #{of}")
      end

      # Also dies on a git before 2.31, with which a worktree in the middle of a rebase
      # would pass for a free one. Such a git prints the option it does not know instead
      # of failing, so the version needs no call of its own.
      def require_repo
        dir = out("rev-parse --path-format=absolute --git-dir")
        return if dir.start_with?("/")

        version = out("--version").delete_prefix("git version ")
        Output.die("git is not installed, or not on your PATH") if version.empty?
        Output.die("git 2.31 or later is needed, but this is git #{version}") if dir.start_with?("--path-format")
        Output.die("not a git repository")
      end
    end
  end
end
