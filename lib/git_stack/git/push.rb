# frozen_string_literal: true

module GitStack
  class Git
    # One push of a branch to the same name on a remote, and how it went.
    class Push
      class << self
        # `expected` is the commit the remote must still be at. With "", the
        # remote-tracking ref stands in for it, with `--force-if-includes`: a ref merely
        # refreshed by a background fetch does not count as seen. With `create`, the
        # remote must have no such branch.
        #
        # `LC_ALL=C` because the lease failure is told apart by git's message.
        def run(branch, remote, expected, create:, set_upstream:)
          dst = Branches.ref(branch)
          lease = expected.empty? ? "--force-with-lease=#{Git.sh(dst)} --force-if-includes" : "--force-with-lease=#{Git.sh("#{dst}:#{expected}")}"
          lease = "--force-with-lease=#{Git.sh("#{dst}:")}" if create
          upstream = set_upstream ? " --set-upstream" : ""
          # `--porcelain`, not `--quiet`, which also drops the status line that tells an
          # up-to-date ref ("=") from a pushed one.
          args = "--porcelain#{upstream} #{lease} #{Git.sh(remote)} #{Git.sh("#{dst}:#{dst}")}"
          out = `LC_ALL=C #{Git.command("push #{args}")} 2>&1`
          pushed = $? == 0
          new(pushed, Rows.unpack(out), dst)
        end
      end

      def initialize(pushed, lines, dst)
        @pushed = pushed
        @lines = lines
        @dst = dst
      end

      def pushed? = @pushed
      def up_to_date? = flag == "="
      def new_branch? = flag == "*"

      # Whether it was refused because the remote has commits not seen here.
      def stale?
        @lines.any? { it.include?("stale info") || it.include?("remote ref updated since checkout") }
      end

      # Why it failed, from all git printed. A server's reason comes before git's own
      # lines, and `--porcelain` ends with "Done" even then.
      def reason
        said = @lines.map(&:strip).reject { it == "Done" || it.start_with?("To ") }
        said = said.map { it.start_with?("!\t") ? Rows.field(it, 2) : it }
        said.empty? ? "git push failed" : Git.says(said.join("\n"))
      end

      private

      # The character git puts first on the line about the branch.
      def flag
        status = @lines.find { it.include?("\t#{@dst}:#{@dst}\t") } || ""
        status[0..0]
      end
    end
  end
end
