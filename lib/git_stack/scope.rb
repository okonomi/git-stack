# frozen_string_literal: true

module GitStack
  # Which stacks a `restack` or `sync` set out to replay: their roots, the anchor it
  # runs under ("" for none), and how many orphaned stacks it leaves to others.
  class StackScope
    # `restack`: only the stack `branch` is in. Anything more would rebase branches
    # the user never named.
    def self.current_stack(topology, branch)
      new([topology.stack_root(branch)], "", 0)
    end

    # `sync`: also every orphaned stack, because `tree` prints "run sync" beside an
    # orphan wherever it is run (#55). An untracked but live parent is not broken, so
    # it never widens the scope.
    #
    # Run from an anchor or a stack on one, it is that anchor's stacks and only its
    # own orphans. The orphans of other worktrees are left to them, unless `all`:
    # their stacks may be mid-edit there, and healing them rebases branches this
    # worktree never touched.
    def self.for_sync(topology, branch, trunks, all)
      anchor = GitStack.scope_anchor(branch, GitStack.live_anchors)
      return new(topology.rebase_roots(topology.stack_root(branch)), "", 0) if anchor.empty?

      members = GitStack.anchor_memberships
      orphans = topology.orphan_roots
      mine = orphans.select { |name| all || members[name] == anchor }
      roots = topology.with_roots(GitStack.anchor_stacks(topology, members, anchor, trunks), mine)
      new(roots, anchor, orphans.length - mine.length)
    end

    def initialize(roots, anchor, outside)
      @roots = roots
      @anchor = anchor
      @outside = outside
    end

    def roots
      @roots
    end

    def anchor
      @anchor
    end

    def outside
      @outside
    end
  end

  # The anchor whose scope `sync` runs in from `branch`: the anchor itself, or the
  # one `branch`'s stack records. "" outside any. `anchors` is `live_anchors`, so
  # a stack still naming an unregistered anchor is not scoped by it.
  def self.scope_anchor(branch, anchors)
    return branch if anchors.include?(branch)

    anchor = get_anchor(branch)
    anchors.include?(anchor) ? anchor : ""
  end
end
