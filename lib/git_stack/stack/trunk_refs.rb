# frozen_string_literal: true

module GitStack
  module Stack
    # The ref each trunk's children restack onto: its upstream with
    # `stack.trunkUpstream` (see `upstream_enabled?`), else the local branch.
    #
    # `git fetch` updates the upstream (`origin/main`) from any worktree -- unlike the
    # local trunk, which is usually checked out in another one and refuses both `pull`
    # and `fetch origin main:main` there. Off by default: it moves the base off a `main`
    # the user just pulled, drops unpushed trunk commits from it, and has `sync` touch
    # the network.
    #
    # `stackParent` still names the trunk branch. The upstream is resolved per run,
    # per trunk, so a trunk without one keeps its local ref.
    class TrunkRefs
      class << self
        def load(trunks)
          from_rows(rows(trunks.names))
        end

        # From what `TrunkRefs.rows` returned, for `Commands::Sync`, which fetches between
        # the two.
        def from_rows(rows) = new(present_upstreams(rows))

        # `stack.trunkUpstream` as a boolean. A value git cannot read as one dies rather
        # than reading as false, which would silently restack onto the stale local trunk.
        #
        # Unset, it follows `stack.defaultSync`: a github stack is merged into the trunk
        # as GitHub sees it, and the stale local trunk would count GitHub's own merges
        # as the stack's commits. `mode github` writes it outright (see
        # `Github.follow_trunk_upstream`).
        def upstream_enabled?
          raw = Git.out("config --get stack.trunkUpstream")
          return Git.out("config --get stack.defaultSync") == "github" if raw.empty?

          value = Git.out("config --type=bool --get stack.trunkUpstream")
          Output.die("stack.trunkUpstream must be true or false, not '#{raw}'") if value.empty?
          value == "true"
        end

        # The rows of `upstream_rows`, or none unless `stack.trunkUpstream` is on.
        def rows(trunks) = upstream_enabled? ? upstream_rows(trunks) : []

        # "<trunk>\t<upstream ref>\t<remote>" for every trunk with an upstream.
        #
        # `for-each-ref`'s `%(upstream)`, not `<trunk>@{upstream}`: that is a rev, so a
        # tag named after the trunk makes it ambiguous (#96), and `refs/heads/main@{u}`
        # is not accepted either.
        def upstream_rows(trunks)
          refs = trunks.map { " #{Git::Branches.ref(it)}" }.join
          out = Git.out("for-each-ref --format='%(refname)%09%(upstream)%09%(upstream:remotename)'#{refs}")
          # The pattern also matches a level down (`main` finds `main/x`), hence the
          # exact-name test.
          Rows.unpack(out).map { |row| row.delete_prefix("refs/heads/") }.select do |row|
            trunks.include?(Rows.field(row, 0)) && !Rows.field(row, 1).empty?
          end
        end

        private

        # trunk -> upstream ref. A trunk whose upstream is not there (never fetched, or
        # deleted on the remote) keeps its local ref, and says so. A method of its
        # own because a `{}` filled and passed to `new` in one body widens to untyped under
        # Spinel.
        def present_upstreams(rows)
          upstreams = {}
          rows.each do |row|
            trunk = Rows.field(row, 0)
            up = Rows.field(row, 1)
            if Git.ok?("rev-parse --verify --quiet #{Git.sh(up)}")
              upstreams[trunk] = up
            else
              Output.info "warning: trunk '#{trunk}' has no '#{Git::Branches.label(up)}' yet; using the local branch"
            end
          end
          upstreams
        end
      end

      def initialize(upstreams)
        @upstreams = upstreams
      end

      # The upstream `trunk`'s children restack onto, or "" for the local branch.
      def upstream_of(trunk) = @upstreams[trunk] || ""

      # The full ref a child of `parent` is restacked onto and measured against. Only a
      # trunk has an upstream here; any other parent is its own branch.
      def ref_of(parent)
        up = upstream_of(parent)
        up.empty? ? "refs/heads/#{parent}" : up
      end
    end
  end
end
