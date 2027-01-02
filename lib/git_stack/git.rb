# frozen_string_literal: true

module GitStack
  # Running git. `Push` and the writes in `Config` need both the output and the status,
  # and run what `command` gives them. Every other git command goes through the rest.
  #
  # Need the output: `out`, or `out!` where a failure must stop the run, or `records!`
  # for values that may hold a newline. Need only
  # success: `ok?`, or `run` when git's own messages should reach the user (only
  # `Head.checkout!`, for "Switched to branch"). Need git's reason: `error`.
  class Git
    class << self
      # Quote a single argument for a shell command.
      def sh(arg) = "'#{arg.to_s.gsub("'") { "'\\''" }}'"

      # `git <subcmd>` to put in a shell line, printed here for GIT_STACK_DEBUG: call it
      # where the line is run, and only there.
      def command(subcmd)
        Output.debug("git #{subcmd}")
        "git #{subcmd}"
      end

      # The status is read as `$? == 0` on its own line: Spinel drops the boolean when a
      # bare `system` is the method's last expression.
      def ok?(subcmd)
        system("#{command(subcmd)} >/dev/null 2>&1")
        $? == 0
      end

      # The trimmed stdout of `git <subcmd>`, or "" on failure.
      def out(subcmd)
        `#{command(subcmd)} 2>/dev/null`.strip
      end

      # The stdout of `git <subcmd>` given `lines` on stdin, unstripped, or "" on failure.
      def fed(subcmd, lines)
        # Redirected up front, as the input has to come last.
        `2>/dev/null #{command("#{subcmd} <<'EOF'\n#{lines.join("\n")}\nEOF")}\n`
      end

      # `out`, but raising when git fails. For what looks for branches: one that is not
      # found reads as deleted, and `sync` would reparent healthy branches onto trunk, or
      # any command unregister an anchor.
      def out!(subcmd)
        out = `#{command(subcmd)} 2>/dev/null`
        raise Error, "scan failed: git #{subcmd}" unless $? == 0

        out.strip
      end

      # The NUL-terminated records a `git config` read prints, unstripped: one may end in
      # a blank value. Raises like `out!`, except on status 1, by which git says that
      # nothing matched.
      def records!(subcmd)
        out = `#{command(subcmd)} 2>/dev/null; [ $? -le 1 ]`
        raise Error, "scan failed: git #{subcmd}" unless $? == 0

        out.split("\0")
      end

      # `git <subcmd>`'s own words when it fails, never ""; or "" on success.
      # `GIT_ADVICE=0` leaves out git's hints, which `says` cannot recognise once git
      # translates them.
      def error(subcmd)
        err = `GIT_ADVICE=0 #{command(subcmd)} 2>&1 >/dev/null`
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
        system(command(subcmd))
        $? == 0
      end

      # Also raises on a git before 2.31, with which a worktree in the middle of a rebase
      # would pass for a free one. Such a git prints the option it does not know instead
      # of failing, so the version needs no call of its own.
      def require_repo
        dir = out("rev-parse --path-format=absolute --git-dir")
        return if dir.start_with?("/")

        version = out("--version").delete_prefix("git version ")
        raise Error, "git is not installed, or not on your PATH" if version.empty?
        raise Error, "git 2.31 or later is needed, but this is git #{version}" if dir.start_with?("--path-format")

        raise Error, "not a git repository"
      end
    end
  end
end
