# frozen_string_literal: true

module GitStack
  # The in-memory topology of the stack forest: recorded parents, and the children
  # index inverted from them.
  #
  # Broader than a valid tree on purpose. Config may hold a parent whose ref was
  # deleted, an untracked parent, or a hand-written cycle, and `tree` has to show
  # them for `sync`/`drop` to repair. New edges go through `validate_new_parent!`.
  #
  #   @parents   branch -> recorded parent           (config scan, trunks dropped)
  #   @branches  the set of existing local branches
  #   @children  parent -> "<child>\n<child>\n..."    (packed, see pack_lines)
  class StackTopology
    def self.from_scan(branches, trunks, scan)
      topology = new(branches, trunks)
      topology.load(scan)
      topology
    end

    def initialize(branches, trunks)
      @parents = {}
      @branches = branches
      @trunks = Set.new(trunks)
      @children = {}
      # Explicit nil, or Spinel infers `-> String` from the last assignment.
      nil
    end

    # Parse a `scan_stack_config` string into the indexes. git lowercases the
    # variable name, hence `stackparent`.
    #
    # Two kinds of record are dropped here, so no reader has to retest them:
    #
    #   * A trunk's parent. Old or hand-written ones exist, and honouring one would
    #     let `restack` rebase a shared trunk onto another trunk.
    #   * An empty or blank value, which `get_parent` reads as "no parent".
    #     Indexed, it drew the branch as a root measured against the wrong trunk
    #     (#73). `--get-regexp` prints the key plus one space for an empty value,
    #     so without the strip it parsed differently on the last line.
    def load(scan)
      GitStack.unpack_lines(scan).each do |line|
        space = line.index(" ")
        next if space.nil?

        key = line[0...space]
        value = line[(space + 1)..-1].strip
        next if value.empty?

        name = key.sub(/^branch\./, "").sub(/\.stackparent$/, "")
        next if trunk?(name)

        @parents[name] = value
      end
      index_children
      nil
    end

    def trunk?(name)
      @trunks.include?(name)
    end

    # True when `name` records a parent. Says nothing about the ref (that is
    # `branch?`); a trunk answers false.
    def tracked?(name)
      !@parents[name].nil?
    end

    # Reset first: rows are appended, so a second `load` would list every child
    # twice and `up` would see "multiple children".
    def index_children
      @children = {}
      @parents.each do |name, value|
        row = @children[value]
        @children[value] = row.nil? ? "#{name}\n" : "#{row}#{name}\n"
      end
      nil
    end

    # "" when none is recorded, which is always the case for a trunk.
    def parent_of(branch)
      parent = @parents[branch]
      parent.nil? ? "" : parent
    end

    # The sorted children of `branch`.
    #
    # `.to_s` guards against Spinel widening `@children` again: a widened value
    # splits to `unknown`, and iterating that is a baked-in NoMethodError. A no-op
    # while the field stays concrete.
    def children_of(branch)
      row = @children[branch]
      return [] if row.nil?

      GitStack.unpack_lines(row.to_s).sort
    end

    # The only view the snapshot gets of the parent index.
    def tracked_branches
      @parents.keys
    end

    # The subtree at `root` in pre-order (siblings sorted), one "<depth>\t<branch>"
    # line per node, `root` at depth 0. The cycle guard lives here once.
    def order(root)
      walk_order(root, 0, Set.new, "")
    end

    # Readers for one `order` line. A tab-less line answers "" (and depth 0), which
    # callers skip.
    def order_line_branch(line)
      GitStack.tab_tail(line)
    end

    def order_line_depth(line)
      GitStack.tab_head(line).to_i
    end

    # `order` without depths, for callers that traverse but never render. Decoded
    # from `order` so the two cannot disagree on order or on cycles.
    def order_branches(root)
      order(root).split("\n").map { |line| order_line_branch(line) }.reject { |name| name.empty? }
    end

    # Yields (branch, depth) in pre-order, so the packed rows never leave this class.
    def each_preorder(root)
      order(root).split("\n").each do |line|
        branch = order_line_branch(line)
        next if branch.empty?

        yield branch, order_line_depth(line)
      end
      nil
    end

    # `visited` stops a hand-edited cycle. `acc` is threaded and returned rather
    # than mutated, which keeps it a concrete String.
    def walk_order(branch, depth, visited, acc)
      return acc if visited.include?(branch)
      visited.add(branch)
      acc = "#{acc}#{depth}\t#{branch}\n"

      row = @children[branch]
      return acc if row.nil?

      # `.to_s`: see children_of.
      GitStack.unpack_lines(row.to_s).sort.each do |child|
        acc = walk_order(child, depth + 1, visited, acc)
      end
      acc
    end

    def branch?(name)
      @branches.include?(name)
    end

    # The roots `tree` draws besides the trunks: the top of every tracked stack the
    # trunk walk cannot reach, because its parent was deleted or still exists but
    # is untracked (#58).
    #
    # Each branch climbs to its root rather than being tested where it sits, so the
    # answer does not depend on how branches sort. A root resting on a trunk is
    # dropped: the trunk walk already draws it. The whole emitted subtree is marked
    # covered, not just the root, because members of a cycle each climb to a
    # different root.
    def detached_roots
      roots = []
      covered = Set.new
      # `.sort` is safe on `.keys`: the hash widened on its values only.
      @parents.keys.sort.each do |name|
        next if covered.include?(name)

        root = detached_root(name)
        next if trunk?(parent_of(root))

        roots << root
        covered.merge(order_branches(root))
      end
      roots
    end

    # `detached_roots` whose ref still exists, for callers that move to a root
    # rather than draw it. A phantom would fail in `checkout!` with git's words, and
    # `containing_trunk` would hand it to the primary trunk. A named query rather
    # than a filter at each caller, so the next caller cannot forget it (#85).
    def live_detached_roots
      detached_roots.select { |root| branch?(root) }
    end

    # Every existing branch whose recorded parent's ref is gone: what `sync` heals,
    # wherever it sits in the forest (#55). A phantom (config outliving its ref) is
    # skipped; its live children are orphans in their own right.
    #
    # Narrower than `detached_roots`, since a live untracked parent is not broken.
    def orphan_roots
      @parents.keys.sort.select { |name| branch?(name) && parent_missing?(name) }
    end

    # The roots one `sync` pass replays from: `root`'s stack plus every orphaned
    # one. An orphan already inside an earlier root's subtree is dropped, so no
    # stack is replayed twice.
    def rebase_roots(root)
      orphans = orphan_roots
      return [root] if orphans.empty?

      with_roots([root], orphans)
    end

    # `roots` followed by each of `extra` not already inside an earlier subtree.
    def with_roots(roots, extra)
      acc = roots.map { |root| root }
      covered = Set.new
      roots.each { |root| covered.merge(order_branches(root)) }
      extra.each do |name|
        next if covered.include?(name)

        acc << name
        covered.merge(order_branches(name))
      end
      acc
    end

    # The root `tree` draws for `branch`'s stack. Unlike `stack_root`, it climbs past
    # a missing parent, to draw the row that says "run sync".
    def detached_root(branch)
      climb_to_root(branch, false)
    end

    # True when the recorded parent exists but is untracked. `tree` then draws this
    # branch at trunk-child indent, so its row has to name the parent `restack`
    # really rebases onto.
    def untracked_parent?(branch)
      parent = parent_of(branch)
      return false if parent.empty? || trunk?(parent) || tracked?(parent)

      branch?(parent)
    end

    # True when the recorded parent's ref is gone. Unlike an untracked parent, not a
    # valid edge for restack or drop.
    def parent_missing?(branch)
      parent = parent_of(branch)
      !parent.empty? && !branch?(parent)
    end

    # True when a dropped branch's children cannot reconnect to its parent (none
    # recorded, or its ref is gone), so a trunk has to stand in. Callers ask before
    # paying for `containing_trunk`.
    def reconnect_needs_trunk?(branch)
      parent = parent_of(branch)
      parent.empty? || !branch?(parent)
    end

    # A live parent, tracked or not, is the exact target; otherwise `fallback_trunk`.
    def reconnect_target(branch, fallback_trunk)
      return fallback_trunk if reconnect_needs_trunk?(branch)

      parent_of(branch)
    end

    # The root `restack`/`sync` replay from. Stops at an untracked parent, as
    # `detached_root` does, so `restack` never names a root `tree` does not draw
    # (#80); and at a missing parent, which is nothing to replay onto.
    def stack_root(branch)
      climb_to_root(branch, true)
    end

    # Walk up recorded parents and answer the last branch reached. Stops at a trunk,
    # at no parent, at a parent outside the tracked graph, and (with `require_ref`)
    # at a parent whose ref is gone. `seen` breaks a hand-edited cycle, which then
    # renders as a root. It is a Hash, not a Set: Spinel's Set scans an Array on
    # every `include?`, which makes the climb quadratic on a long chain.
    def climb_to_root(branch, require_ref)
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

    # True if making `new_parent` the parent of `branch` would close a cycle.
    # `seen` is a Hash for the same reason as in `climb_to_root`.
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

    # `verb` words the cycle error for the calling command.
    def validate_new_parent!(branch, candidate, verb)
      GitStack.die("branch '#{candidate}' does not exist") unless branch?(candidate)
      GitStack.die("a branch cannot be its own parent") if candidate == branch
      GitStack.die("'#{candidate}' is downstream of '#{branch}'; #{verb} would create a cycle") if would_cycle?(branch, candidate)
      nil
    end
  end

  # Reads config and refs, and builds the topology or the rendering snapshot from
  # them.
  class StackRepository
    def self.load_topology(trunks)
      # Config before refs, as it always was, so a ref/config change racing the
      # command behaves as it always has.
      scan = GitStack.scan_stack_config
      branches = GitStack.existing_branches
      StackTopology.from_scan(branches, trunks, scan)
    end

    def self.load_snapshot(trunks)
      StackSnapshot.new(load_topology(trunks), GitStack.trunk_onto_refs(GitStack.trunk_upstream_rows(trunks)))
    end
  end

  # The topology plus ahead/behind counts, for rendering.
  #
  # Holds no trunk: resolving one per node would cost a `rev-list` per trunk per
  # node, in the scan built to keep `tree` off per-node subprocesses. The rows that
  # once needed one are dropped by `load` (#73).
  class StackSnapshot
    # `onto` as in `restack_subtree`, so `tree` measures a trunk child against the
    # same ref `restack` would replay it onto.
    def initialize(topology, onto)
      @topology = topology
      @onto = onto
      @ab = GitStack.ahead_behind_index(scan_ahead_behind)
      nil
    end

    def topology
      @topology
    end

    # The full ref `branch` is measured against (see `parent_ref`).
    def parent_ref_of(branch)
      GitStack.parent_ref(@topology.parent_of(branch), @onto)
    end

    # The upstream `trunk`'s children restack onto, or "" for the local branch.
    def upstream_of(trunk)
      up = @onto[trunk]
      up.nil? ? "" : up
    end

    # [behind, ahead]; [-1, -1] tells the renderer to ask per branch instead (git
    # without the batched atom).
    def ahead_behind_of(branch)
      packed = @ab[branch]
      return [-1, -1] if packed.nil?

      fields = packed.split("\t")
      return [-1, -1] if fields.length != 2

      [fields[0].to_i, fields[1].to_i]
    end

    def scan_ahead_behind
      pairs = ""
      @topology.tracked_branches.each do |name|
        next unless @topology.branch?(name)

        parent = @topology.parent_of(name)
        next unless @topology.branch?(parent)

        pairs = "#{pairs}#{name}\t#{GitStack.parent_ref(parent, @onto)}\n"
      end

      result = ""
      GitStack.unpack_lines(pairs).each_slice(AHEAD_BEHIND_CHUNK) do |chunk|
        result = "#{result}#{GitStack.ahead_behind_chunk(GitStack.pack_lines(chunk))}"
      end
      result
    end
  end
end
