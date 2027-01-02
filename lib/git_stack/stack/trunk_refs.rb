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
        # trunk GitHub merges into, and return whether that wrote it. Written, not
        # implied, so it shows in `git config`. An explicit false is the user's choice.
        def follow_upstream!
          return false unless Settings.value_of("stack.trunkUpstream").empty?

          Settings.set("stack.trunkUpstream", "true")
          true
        end

        # A value git cannot read as a boolean raises rather than reading as false, which
        # would silently restack onto the stale local trunk.
        #
        # Unset, it follows `stack.defaultSync`: against a stale local trunk, GitHub's
        # own merges would count as the stack's commits.
        def upstream_enabled?
          raw = Settings.value_of("stack.trunkUpstream")
          return Settings.value_of("stack.defaultSync") == "github" if raw.empty?

          value = Settings.boolean_of("stack.trunkUpstream")
          raise Error, "stack.trunkUpstream must be true or false, not '#{raw}'" if value.empty?

          value == "true"
        end

        private

        # trunk -> upstream ref. A trunk whose upstream was never fetched, or is gone,
        # keeps its local ref. Apart from `from_upstreams` because a `{}` filled and passed
        # to `new` in one body widens to untyped under Spinel.
        def fetched_refs(upstreams)
          refs = {}
          upstreams.branches.each do |trunk|
            up = upstreams.ref_of(trunk)
            rev = Git::Rev.new(up)
            if Git::Commits.sha_of(rev).empty?
              Output.warning "trunk '#{trunk}' has no '#{rev.label}' yet; using the local branch"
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

      # What a child of `parent` is restacked onto and measured against.
      def ref_of(parent)
        up = upstream_of(parent)
        up.empty? ? Git::Rev.branch(parent) : Git::Rev.new(up)
      end
    end
  end
end
