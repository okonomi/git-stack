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

      # A failed fetch only warns: offline, the last fetched upstream is still a better
      # base than giving up.
      def fetch_all(remotes)
        remotes.each { |remote| fetch_from(remote, "; using what was fetched last") }
        nil
      end

      def fetch_once(remote)
        fetch_from(remote, "") unless @results.key?(remote)
        @results[remote] == "ok"
      end

      private

      # `instead` is what the caller does without it, for the warning.
      def fetch_from(remote, instead)
        Output.info "fetching #{Color.cyan(remote)}"
        err = Git.error("fetch --quiet #{Git.sh(remote)}")
        @results[remote] = err.empty? ? "ok" : "failed"
        Output.info "warning: fetching '#{remote}' failed#{instead}. #{Git.says(err)}" unless err.empty?
        nil
      end
    end
  end
end
