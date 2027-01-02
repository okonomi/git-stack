# frozen_string_literal: true

module GitStack
  module Stack
    # The stack forest in memory: recorded parents, and the children index inverted from
    # them.
    #
    # Broader than a valid tree on purpose. Config may hold a deleted parent, an
    # untracked one, or a hand-written cycle, and `tree` has to show them for
    # `sync`/`drop` to repair.
    #
    #   @parents   branch -> recorded parent           (config scan, trunks dropped)
    #   @branches  the set of existing local branches
    #   @children  parent -> "<child>\n<child>\n..."   (Spinel widens Array values)
    class Topology
      attr_reader :trunks

      class << self
        def load(trunks)
          # Config before refs. The other way round, a branch created between the two and
          # already recorded as a parent would read as missing, and `sync` would move its
          # children onto a trunk.
          parents = Branch.parents
          branches = Git::Branches.all
          new(branches, trunks, parents)
        end
      end

      # Two kinds of record in `parents` are dropped here, so no reader has to retest
      # them:
      #
      #   * A trunk's parent, or `restack` would rebase a shared trunk.
      #   * A parent of no branch, from a hand-written `[branch ""]`.
      def initialize(branches, trunks, parents)
        # Not filled into a `{}`, which widens to untyped under Spinel.
        @parents = parents.reject { |name, _parent| name.empty? || trunks.member?(name) }
        @branches = branches
        @trunks = trunks
        @children = {}
        index_children
      end

      def trunk?(name) = @trunks.member?(name)

      # True when `name` records a parent. Says nothing about the ref (that is
      # `branch?`); a trunk answers false.
      def tracked?(name) = @parents.key?(name)

      # "" when none is recorded, which is always the case for a trunk.
      def parent_of(branch) = @parents[branch] || ""

      # `.to_s` is for a branch without any. It also keeps the split typed under Spinel.
      def children_of(branch)
        Rows.unpack(@children[branch].to_s).sort
      end

      def tracked_branches = @parents.keys

      # The subtree at `root` in pre-order (siblings sorted), `root` first.
      def order_branches(root)
        branches = []
        walk_order(root, 0, Set.new, branches, [])
        branches
      end

      # `order_branches` of each of `roots`, one after the other.
      def order_stacks(roots)
        branches = []
        roots.each { branches.concat(order_branches(it)) }
        branches
      end

      # Yields (branch, depth) in the same order, `root` at depth 0.
      def each_preorder(root)
        branches = []
        depths = []
        walk_order(root, 0, Set.new, branches, depths)
        branches.each_with_index { |branch, i| yield branch, depths[i] }
        nil
      end

      def branch?(name) = @branches.include?(name)

      # The roots `tree` draws besides the trunks: the top of every stack whose parent
      # was deleted, or exists but is untracked (#58).
      #
      # Each branch climbs to its root, so the answer does not depend on how branches
      # sort. The whole subtree is marked covered, because members of a cycle each climb
      # to a different root.
      def detached_roots
        roots = []
        covered = Set.new
        @parents.keys.sort.each do |name|
          next if covered.include?(name)

          root = detached_root(name)
          next if trunk?(parent_of(root))

          roots << root
          covered.merge(order_branches(root))
        end
        roots
      end

      # For callers that check a root out rather than draw it: config can outlive its
      # ref (#85).
      def live_detached_roots = detached_roots.select { branch?(it) }

      # Every existing branch whose recorded parent's ref is gone: what `sync` heals,
      # wherever it sits in the forest (#55).
      def orphan_roots
        @parents.keys.sort.select { |name| branch?(name) && parent_missing?(name) }
      end

      # `root`'s stack plus every orphaned one, none of them twice.
      def rebase_roots(root)
        orphans = orphan_roots
        return [root] if orphans.empty?

        with_roots([root], orphans)
      end

      # `roots` followed by each of `extra` not already inside an earlier subtree.
      def with_roots(roots, extra)
        acc = roots.dup
        covered = Set.new
        roots.each { covered.merge(order_branches(it)) }
        extra.each do |name|
          next if covered.include?(name)

          acc << name
          covered.merge(order_branches(name))
        end
        acc
      end

      # `tree` draws such a branch like a trunk's child, so its row has to name the
      # parent `restack` really rebases onto.
      def untracked_parent?(branch)
        parent = parent_of(branch)
        return false if parent.empty? || trunk?(parent) || tracked?(parent)

        branch?(parent)
      end

      def parent_missing?(branch)
        parent = parent_of(branch)
        !parent.empty? && !branch?(parent)
      end

      # True when a dropped branch's children cannot reconnect to its parent, so a trunk
      # has to stand in. Asked before paying for `Trunks#containing`.
      def reconnect_needs_trunk?(branch)
        parent = parent_of(branch)
        parent.empty? || !branch?(parent)
      end

      def reconnect_target(branch, fallback_trunk)
        return fallback_trunk if reconnect_needs_trunk?(branch)

        parent_of(branch)
      end

      # The root `restack`/`sync` replay from: the one `tree` draws (#80), except that
      # it stops at a missing parent, which is nothing to replay onto.
      def stack_root(branch) = climb_to_root(branch, require_ref: true)

      # `verb` words the cycle error for the calling command.
      def validate_new_parent!(branch, candidate, verb)
        raise Error, "branch '#{candidate}' does not exist" unless branch?(candidate)
        raise Error, "a branch cannot be its own parent" if candidate == branch
        raise Error, "'#{candidate}' is downstream of '#{branch}'; #{verb} would create a cycle" if would_cycle?(branch, candidate)

        nil
      end

      # Raises if stacking a new branch on `parent` would fork a github stack, which
      # GitHub keeps linear. `moving`, the branch being placed, may already sit on
      # `parent`.
      def refuse_github_fork!(parent, moving)
        return unless tracked?(parent)

        others = children_of(parent).reject { it == moving }
        return if others.empty?
        return unless Branch.new(parent).github?

        raise Error, "'#{parent}' is in a github stack and already has '#{others.first}' on it; a github stack must stay linear"
      end

      # Raises unless the stack at `root` rests on a trunk. GitHub has no other branch to
      # open the bottom pull request onto, and says so only after the push.
      def refuse_github_base!(root)
        parent = parent_of(root)
        return if trunk?(parent)

        raise Error, "'#{root}': parent '#{parent}' no longer exists; run '#{PROG} sync' first" unless branch?(parent)

        raise Error, "'#{root}' is stacked on '#{parent}', which is in no stack; run '#{PROG} track' on '#{parent}' first"
      end

      private

      def index_children
        @parents.each do |name, value|
          @children[value] = "#{@children[value]}#{name}\n"
        end
        nil
      end

      # Two arrays rather than a Hash from branch to depth, which Spinel widens.
      # `visited` stops a hand-edited cycle.
      def walk_order(branch, depth, visited, branches, depths)
        return unless visited.add?(branch)

        branches << branch
        depths << depth
        children_of(branch).each { walk_order(it, depth + 1, visited, branches, depths) }
        nil
      end

      # The root `tree` draws for `branch`'s stack. Unlike `stack_root`, it climbs past
      # a missing parent, to draw the row that says "run sync".
      def detached_root(branch) = climb_to_root(branch, require_ref: false)

      # The last branch reached by walking up recorded parents. `seen` breaks a
      # hand-edited cycle. It is a Hash because Spinel's Set scans an Array on every
      # `include?`.
      def climb_to_root(branch, require_ref:)
        seen = {}
        loop do
          seen[branch] = true
          parent = parent_of(branch)
          break if parent.empty? || trunk?(parent)
          break unless tracked?(parent)
          break if require_ref && !branch?(parent)
          break if seen.key?(parent)

          branch = parent
        end
        branch
      end

      # `seen` is a Hash as in `climb_to_root`.
      def would_cycle?(branch, new_parent)
        seen = {}
        cur = new_parent
        loop do
          return true if cur == branch
          break if cur.empty? || trunk?(cur)
          break if seen.key?(cur)
          break unless branch?(cur)

          seen[cur] = true
          cur = parent_of(cur)
        end
        false
      end
    end
  end
end
