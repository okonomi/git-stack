# frozen_string_literal: true

module GitStack
  # The ref each trunk's children restack onto: its upstream with
  # `stack.trunkUpstream` (see `trunk_upstream_enabled?`), else the local branch.
  class TrunkRefs
    def self.load(trunks)
      from_rows(GitStack.trunk_upstream_rows(trunks.names))
    end

    # From `trunk_upstream_rows`, for `Commands::Sync`, which fetches between the
    # two.
    def self.from_rows(rows)
      new(present_upstreams(rows))
    end

    # trunk -> upstream ref. A trunk whose upstream is not there (never fetched, or
    # deleted on the remote) keeps its local ref, and says so. Apart from
    # `from_rows` for the reason `Worktrees.other_checkouts` is.
    def self.present_upstreams(rows)
      upstreams = {}
      rows.each do |row|
        trunk = GitStack.tab_field(row, 0)
        up = GitStack.tab_field(row, 1)
        if GitStack.git_ok("rev-parse --verify --quiet #{GitStack.sh(up)}")
          upstreams[trunk] = up
        else
          GitStack.info "warning: trunk '#{trunk}' has no '#{GitStack.ref_label(up)}' yet; using the local branch"
        end
      end
      upstreams
    end

    def initialize(upstreams)
      @upstreams = upstreams
      nil
    end

    # The upstream `trunk`'s children restack onto, or "" for the local branch.
    def upstream_of(trunk)
      up = @upstreams[trunk]
      up.nil? ? "" : up
    end

    # The full ref a child of `parent` is restacked onto and measured against. Only a
    # trunk has an upstream here; any other parent is its own branch.
    def ref_of(parent)
      up = upstream_of(parent)
      up.empty? ? "refs/heads/#{parent}" : up
    end
  end
end
