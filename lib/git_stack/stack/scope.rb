# frozen_string_literal: true

module GitStack
  module Stack
    # Which stacks a `sync` set out to update: their roots, the anchor it runs under
    # ("" for none), and how many orphaned stacks it leaves to others.
    class Scope
      attr_reader :roots, :anchor, :outside

      class << self
        # The stack `branch` is in, and every orphaned stack, because `tree` prints "run
        # sync" beside an orphan wherever it is run (#55). An untracked but live parent is
        # not broken, so it never widens the scope.
        #
        # Run from an anchor or a stack on one, it is that anchor's stacks and only its
        # own orphans. The orphans of other worktrees are left to them, unless `all`:
        # their stacks may be mid-edit there, and healing them rebases branches this
        # worktree never touched.
        def for_sync(topology, branch, all)
          anchor = anchor_for(branch, Anchors.live)
          return new(topology.rebase_roots(topology.stack_root(branch)), "", 0) if anchor.empty?

          memberships = AnchorMemberships.load
          orphans = topology.orphan_roots
          mine = orphans.select { |name| all || memberships.anchor_of(name) == anchor }
          roots = topology.with_roots(memberships.stacks_on(anchor, topology), mine)
          new(roots, anchor, orphans.length - mine.length)
        end

        private

        # The anchor whose scope `sync` runs in from `branch`: the anchor itself, or the
        # one `branch`'s stack records. "" outside any. `anchors` is `Anchors.live`, so
        # a stack still naming an unregistered anchor is not scoped by it.
        def anchor_for(branch, anchors)
          return branch if anchors.include?(branch)

          anchor = Config.anchor_of(branch)
          anchors.include?(anchor) ? anchor : ""
        end
      end

      def initialize(roots, anchor, outside)
        @roots = roots
        @anchor = anchor
        @outside = outside
      end
    end
  end
end
