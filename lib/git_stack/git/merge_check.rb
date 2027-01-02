# frozen_string_literal: true

module GitStack
  class Git
    # Which of some branches a trunk already has, however they were merged.
    #
    # Everything is asked for all of them at once. Where git has no answer to that, being
    # older than 2.41 or not knowing one of the bases, each branch is asked about alone.
    class MergeCheck
      # How many branches one command line is given.
      CHUNK = 128
      private_constant :CHUNK

      # `refs` is branch -> the full ref of its trunk, and `bases` is branch -> the commit
      # its own ones start from, for those that have it recorded.
      def initialize(refs, bases)
        @refs = refs
        @bases = bases
        @distances = Distances.load(refs.keys, refs)
        moved = refs.keys.select { distance_of(it).behind > 0 }
        @from_bases = Distances.load(moved.select { bases.key?(it) }, bases)
        @own_bases = find_own_bases(moved)
        ahead = moved.select { distance_of(it).ahead > 0 && !own_base(it, trunk_of(it)).empty? }
        @trees = read_trees(ahead)
        changed = ahead.reject { empty_change?(it) }
        @remerged = remerge(changed)
        @picked = find_picked(changed.reject { remerges_to_nothing?(it) })
      end

      # How much of `branch` its trunk has: "all" up to its tip, its "own" commits, or "".
      def part_of(branch)
        distance = distance_of(branch)
        return "" if distance.behind == 0

        ref = trunk_of(branch)
        base = own_base(branch, ref)
        return "" if base.empty?

        tip = Branches.ref(branch)
        if distance.ahead == 0
          # A standby branch moved up to its trunk by hand looks the same, its base being
          # older. A merge commit leaves the branch off the trunk's own line; moving up
          # puts it on that line.
          line = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(base)}..#{Git.sh(ref)}"))
          return line.include?(Commits.sha_of(tip)) ? "" : "all"
        end
        # Commits that cancel out, or change nothing, would pass both tests below.
        return "" if empty_change?(branch)

        # Squash merge: merging the branch again would change nothing. Lost once the
        # trunk edits the same lines, which is what the patch-ids below survive.
        return "all" if remerges_to_nothing?(branch)

        @picked.include?(branch) ? "own" : ""
      end

      # Where `branch`'s own commits begin, or "" when it has none.
      #
      # Counted from the recorded base. Without that, a branch just created on a parent
      # that then lands would be dropped before its first commit.
      def own_base(branch, ref)
        return @own_bases[branch] || "" if @own_bases.key?(branch) && trunk_of(branch) == ref

        find_own_base(branch, ref)
      end

      private

      def trunk_of(branch) = @refs[branch] || ""

      def distance_of(branch) = @distances.between(trunk_of(branch), branch)

      def find_own_bases(branches)
        found = {}
        branches.each { found[it] = find_own_base(it, trunk_of(it)) }
        found
      end

      def find_own_base(branch, ref)
        tip = Branches.ref(branch)
        base = @bases[branch] || ""
        measured = @from_bases.measured?(branch)
        if measured
          distance = @from_bases.between(base, branch)
          return distance.ahead == 0 ? "" : base if distance.behind == 0
        end

        base = Commits.merge_base(tip, ref) if base.empty? || measured || !Commits.ancestor?(base, tip)
        return "" if base.empty? || Commits.count_beyond(tip, [base]) == 0

        base
      end

      # rev -> its tree, for the trunks, tips and bases of `branches`.
      def read_trees(branches)
        trees = {}
        branches.each_slice(CHUNK) do |group|
          revs = (group.map { trunk_of(it) } + group.map { Branches.ref(it) } + group.map { own_base(it, trunk_of(it)) }).uniq
          rows = Rows.unpack(Git.out("rev-parse #{revs.map { Git.sh("#{it}^{tree}") }.join(" ")}"))
          next if rows.length != revs.length

          revs.each_with_index { |rev, i| trees[rev] = rows[i] }
        end
        trees
      end

      def tree_of(rev)
        @trees[rev] || Commits.sha_of("#{rev}^{tree}")
      end

      # Whether `branch`'s own commits leave every file as it was.
      def empty_change?(branch)
        tree_of(own_base(branch, trunk_of(branch))) == tree_of(Branches.ref(branch))
      end

      # branch -> the tree that merging it into its trunk gives, conflicts and all.
      def remerge(branches)
        trees = {}
        branches.each_slice(CHUNK) do |group|
          pairs = group.map { "#{trunk_of(it)} #{Branches.ref(it)}" }
          # For each pair, its status, its tree, the files in conflict, and an empty field.
          # One that git cannot merge ends the output.
          fields = Git.fed("merge-tree --stdin --write-tree --no-messages", pairs).split("\0")
          at = 0
          group.each do |branch|
            break if at + 1 >= fields.length

            trees[branch] = fields[at + 1]
            at += 2
            at += 1 while at < fields.length && !fields[at].empty?
            at += 1
          end
        end
        trees
      end

      def remerges_to_nothing?(branch)
        merged = remerged_tree(branch)
        !merged.empty? && merged == tree_of(trunk_of(branch))
      end

      # Those of `branches`, which come parents first, whose own commits are all in the
      # trunk as other commits with the same patch.
      #
      # Patch-ids take the longer the further the trunk has moved, so one walk from the
      # top of a stack serves the branches under it.
      def find_picked(branches)
        picked = []
        tips = Branches.tips(branches.map { Branches.ref(it) })
        walked = ""
        marks = marks_of("", "")
        branches.reverse_each do |branch|
          ref = trunk_of(branch)
          tip = tips[Branches.ref(branch)] || ""
          unless walked == ref && marks.key?(tip)
            marks = marks_of(ref, branch)
            walked = ref
          end
          picked << branch if picked?(branch, ref, tip, marks)
        end
        picked
      end

      # commit -> "=<parent>" if `ref` has its patch, else "+<parent>", for what `branch`
      # has over `ref`. Empty if there is a merge commit: trunk commits that a branch
      # higher up merged would not be compared with the branches under it.
      def marks_of(ref, branch)
        marks = {}
        return marks if ref.empty?

        rows = Rows.unpack(Git.out("rev-list --cherry-mark --right-only --parents #{Git.sh(ref)}...#{Git.sh(Branches.ref(branch))}"))
        return marks if rows.any? { it.count(" ") > 1 }

        rows.each do |row|
          commit, parent = row.split
          marks[commit[1..]] = "#{commit[0]}#{parent}"
        end
        marks
      end

      def picked?(branch, ref, tip, marks)
        base = own_base(branch, ref)
        at = tip
        while at != base
          mark = marks[at] || ""
          # Into the trunk's history before the base, where there may be merge commits.
          return picked_alone?(ref, Branches.ref(branch), base) if mark.empty?
          return false if mark.start_with?("+")

          at = mark[1..]
        end
        true
      end

      def picked_alone?(ref, tip, base)
        # `git cherry` passes over merge commits, so it cannot vouch for a range with one.
        return false unless Git.out("rev-list --merges --count #{Git.sh(base)}..#{Git.sh(tip)}") == "0"

        own = Rows.unpack(Git.out("cherry #{Git.sh(ref)} #{Git.sh(tip)} #{Git.sh(base)}"))
        !own.empty? && own.all? { it.start_with?("- ") }
      end

      def remerged_tree(branch)
        known = @remerged[branch] || ""
        return known unless known.empty?

        # Fails on git < 2.38, which has no `--write-tree`, and for unrelated histories.
        rows = Rows.unpack(Git.out_or_empty("merge-tree --write-tree #{Git.sh(trunk_of(branch))} #{Git.sh(Branches.ref(branch))}"))
        rows.first || ""
      end
    end
  end
end
