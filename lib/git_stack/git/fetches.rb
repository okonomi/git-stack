# frozen_string_literal: true

module GitStack
  class Git
    # The remotes a `sync` has fetched, and whether that worked. A `sync` fetches for
    # the trunks' upstreams, then for each github stack, often from the same remote,
    # and a second fetch only repeats the network round trip -- or, offline, the wait.
    class Fetches
      def initialize
        # remote -> "ok"/"failed". Not booleans, which widen a Hash held in a field to
        # untyped.
        @results = {}
        nil
      end

      # The first fetch of the run: each remote a trunk's upstream lives on, `rows` being
      # `Stack::TrunkRefs.rows`. A failed fetch only warns: offline, the last fetched
      # upstream is still a better base than giving up. Remote "." is this repository,
      # with nothing to fetch.
      def fetch_trunks(rows)
        remotes = rows.map { |row| Rows.field(row, 2) }
        remotes.reject { |remote| remote.empty? || remote == "." }.uniq.each do |remote|
          Output.info "fetching #{Output.cyan(remote)}"
          err = Git.error("fetch --quiet #{Git.sh(remote)}")
          @results[remote] = err.empty? ? "ok" : "failed"
          Output.info "warning: fetching '#{remote}' failed; using what was fetched last. #{Git.says(err)}" unless err.empty?
        end
        nil
      end

      # Fetch `remote` unless that was already tried, and say whether it worked.
      def fetch_once(remote)
        unless @results.key?(remote)
          Output.info "fetching #{Output.cyan(remote)}"
          @results[remote] = Git.ok?("fetch --quiet #{Git.sh(remote)}") ? "ok" : "failed"
        end
        @results[remote] == "ok"
      end
    end
  end
end
