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
          from_upstreams(upstreams(trunks.names))
        end

        # For `Commands::Sync`, which fetches between `upstreams` and this.
        def from_upstreams(upstreams) = new(fetched_refs(upstreams))

        # The upstreams in use: none while `stack.trunkUpstream` is off.
        def upstreams(trunks) = Git::Upstreams.load(upstream_enabled? ? trunks : [])

        # Turn `stack.trunkUpstream` on for a stack just made github, so it follows the
        # trunk GitHub merges into. Written, not implied, so it shows in `git config`. An
        # explicit false is the user's choice.
        def follow_upstream
          if Settings.value_of("stack.trunkUpstream").empty?
            Settings.set("stack.trunkUpstream", "true")
            Output.info "set stack.trunkUpstream to true, so github stacks follow the trunk GitHub merges into " \
                        "(this applies to every stack in the repository)"
          elsif !upstream_enabled?
            Output.info "warning: stack.trunkUpstream is false, so this stack restacks onto the local trunk, " \
                        "not the one GitHub merges into; unset it to follow the remote"
          end
          nil
        end

        private

        # A value git cannot read as a boolean dies rather than reading as false, which
        # would silently restack onto the stale local trunk.
        #
        # Unset, it follows `stack.defaultSync`: against a stale local trunk, GitHub's
        # own merges would count as the stack's commits.
        def upstream_enabled?
          raw = Settings.value_of("stack.trunkUpstream")
          return Settings.value_of("stack.defaultSync") == "github" if raw.empty?

          value = Settings.boolean_of("stack.trunkUpstream")
          Output.die("stack.trunkUpstream must be true or false, not '#{raw}'") if value.empty?
          value == "true"
        end

        # trunk -> upstream ref. A trunk whose upstream was never fetched, or is gone,
        # keeps its local ref. Apart from `from_upstreams` because a `{}` filled and passed
        # to `new` in one body widens to untyped under Spinel.
        def fetched_refs(upstreams)
          refs = {}
          upstreams.branches.each do |trunk|
            up = upstreams.ref_of(trunk)
            if Git::Commits.sha_of(up).empty?
              Output.info "warning: trunk '#{trunk}' has no '#{Git::Branches.label(up)}' yet; using the local branch"
            else
              refs[trunk] = up
            end
          end
          refs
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
        up.empty? ? Git::Branches.ref(parent) : up
      end
    end
  end
end
