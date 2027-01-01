# frozen_string_literal: true

module GitStack
  module Stack
    # The ref each trunk's children restack onto: its upstream with
    # `stack.trunkUpstream`, else the local branch. The upstream can be fetched from any
    # worktree, while the local trunk is usually checked out in another one.
    #
    # Off by default: it moves the base off a `main` the user just pulled, drops
    # unpushed trunk commits from it, and has `sync` touch the network.
    class TrunkRefs
      class << self
        def load(trunks)
          from_rows(rows(trunks.names))
        end

        # For `Commands::Sync`, which fetches between `rows` and this.
        def from_rows(rows) = new(present_upstreams(rows))

        # A value git cannot read as a boolean dies rather than reading as false, which
        # would silently restack onto the stale local trunk.
        #
        # Unset, it follows `stack.defaultSync`: against a stale local trunk, GitHub's
        # own merges would count as the stack's commits.
        def upstream_enabled?
          raw = Context.settings.value_of("stack.trunkUpstream")
          return Context.settings.value_of("stack.defaultSync") == "github" if raw.empty?

          value = Context.settings.boolean_of("stack.trunkUpstream")
          Output.die("stack.trunkUpstream must be true or false, not '#{raw}'") if value.empty?
          value == "true"
        end

        def rows(trunks) = upstream_enabled? ? upstream_rows(trunks) : []

        # "<trunk>\t<upstream ref>\t<remote>" for every trunk with an upstream. Not
        # `<trunk>@{upstream}`, which a tag named after the trunk makes ambiguous (#96).
        def upstream_rows(trunks)
          refs = trunks.map { " #{Git::Branches.ref(it)}" }.join
          out = Git.out("for-each-ref --format='%(refname)%09%(upstream)%09%(upstream:remotename)'#{refs}")
          # The pattern also matches a level down (`main` finds `main/x`), hence the
          # exact-name test.
          Rows.unpack(out).map { |row| row.delete_prefix("refs/heads/") }.select do |row|
            trunks.include?(Rows.field(row, 0)) && !Rows.field(row, 1).empty?
          end
        end

        # Turn `stack.trunkUpstream` on for a stack just made github, so it follows the
        # trunk GitHub merges into. Written, not implied, so it shows in `git config`. An
        # explicit false is the user's choice.
        def follow_upstream
          if Context.settings.value_of("stack.trunkUpstream").empty?
            Context.set("stack.trunkUpstream", "true")
            Output.info "set stack.trunkUpstream to true, so github stacks follow the trunk GitHub merges into " \
                        "(this applies to every stack in the repository)"
          elsif !upstream_enabled?
            Output.info "warning: stack.trunkUpstream is false, so this stack restacks onto the local trunk, " \
                        "not the one GitHub merges into; unset it to follow the remote"
          end
          nil
        end

        # The remotes `rows` need fetched, each once. "." is this repository.
        def remotes(rows)
          rows.map { |row| Rows.field(row, 2) }.reject { it.empty? || it == "." }.uniq
        end

        private

        # trunk -> upstream ref. A trunk whose upstream was never fetched, or is gone,
        # keeps its local ref. Apart from `from_rows` because a `{}` filled and passed
        # to `new` in one body widens to untyped under Spinel.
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

      # The full ref a child of `parent` is restacked onto and measured against.
      def ref_of(parent)
        up = upstream_of(parent)
        up.empty? ? "refs/heads/#{parent}" : up
      end
    end
  end
end
