# frozen_string_literal: true

module GitStack
  class Git
    # The remotes a `sync` has fetched, and whether that worked, so that none is fetched
    # twice.
    class Fetches
      def initialize
        # remote -> "ok"/"failed". Not booleans, which widen a Hash held in a field to
        # untyped.
        @results = {}
      end

      # `rows` are `Stack::TrunkRefs.rows`. A failed fetch only warns: offline, the last
      # fetched upstream is still a better base than giving up. Remote "." is this
      # repository.
      def fetch_trunks(rows)
        remotes = rows.map { |row| Rows.field(row, 2) }
        remotes.reject { it.empty? || it == "." }.uniq.each do |remote|
          Output.info "fetching #{Output.cyan(remote)}"
          err = Git.error("fetch --quiet #{Git.sh(remote)}")
          @results[remote] = err.empty? ? "ok" : "failed"
          Output.info "warning: fetching '#{remote}' failed; using what was fetched last. #{Git.says(err)}" unless err.empty?
        end
        nil
      end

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
