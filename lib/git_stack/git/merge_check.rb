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
        @counts = AheadBehind.batch(refs.keys, refs)
        moved = refs.keys.select { behind_ahead(it)[0] > 0 }
        @base_counts = AheadBehind.batch(moved.select { bases.key?(it) }, bases)
        @own_bases = find_own_bases(moved)
        ahead = moved.select { behind_ahead(it)[1] > 0 && !own_base(it, trunk_of(it)).empty? }
        @trees = read_trees(ahead)
        @remerged = remerge(ahead.reject { empty_change?(it) })
      end

      # How much of `branch` its trunk has: "all" up to its tip, its "own" commits, or "".
      def part_of(branch)
        behind, ahead = behind_ahead(branch)
        return "" if behind == 0

        ref = trunk_of(branch)
        base = own_base(branch, ref)
        return "" if base.empty?

        tip = Branches.ref(branch)
        if ahead == 0
          # A standby branch moved up to its trunk by hand looks the same, its base being
          # older. A merge commit leaves the branch off the trunk's own line; moving up
          # puts it on that line.
          line = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(base)}..#{Git.sh(ref)}"))
          return line.include?(Git.out("rev-parse #{tip}")) ? "" : "all"
        end
        # Commits that cancel out, or change nothing, would pass both tests below.
        return "" if empty_change?(branch)

        # Squash merge: merging the branch again would change nothing. Lost once the
        # trunk edits the same lines, which is what the patch-ids below survive.
        merged = remerged_tree(branch)
        return "all" if !merged.empty? && merged == tree_of(ref)

        # `git cherry` passes over merge commits, so it cannot vouch for a range with one.
        return "" unless Git.out("rev-list --merges --count #{Git.sh(base)}..#{tip}") == "0"

        own = Rows.unpack(Git.out("cherry #{Git.sh(ref)} #{tip} #{Git.sh(base)}"))
        !own.empty? && own.all? { it.start_with?("- ") } ? "own" : ""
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

      def behind_ahead(branch) = AheadBehind.within(@counts, trunk_of(branch), branch)

      def find_own_bases(branches)
        found = {}
        branches.each { |branch| found[branch] = find_own_base(branch, trunk_of(branch)) }
        found
      end

      def find_own_base(branch, ref)
        tip = Branches.ref(branch)
        base = @bases[branch] || ""
        packed = @base_counts[branch] || ""
        return packed.end_with?("\t0") ? "" : base if packed.start_with?("0\t")

        base = Git.out("merge-base #{tip} #{Git.sh(ref)}") if base.empty? || !packed.empty? || !Git.ancestor?(Git.sh(base), tip)
        return "" if base.empty? || Git.out("rev-list --count #{Git.sh(base)}..#{tip}") == "0"

        base
      end

      # rev -> its tree, for the trunks, tips and bases of `branches`.
      def read_trees(branches)
        trees = {}
        branches.each_slice(CHUNK) do |group|
          revs = (group.map { trunk_of(it) } + group.map { "refs/heads/#{it}" } + group.map { own_base(it, trunk_of(it)) }).uniq
          rows = Rows.unpack(Git.out("rev-parse #{revs.map { Git.sh("#{it}^{tree}") }.join(" ")}"))
          next if rows.length != revs.length

          revs.each_with_index { |rev, i| trees[rev] = rows[i] }
        end
        trees
      end

      def tree_of(rev)
        @trees[rev] || Git.out("rev-parse #{Git.sh("#{rev}^{tree}")}")
      end

      # Whether `branch`'s own commits leave every file as it was.
      def empty_change?(branch)
        tree_of(own_base(branch, trunk_of(branch))) == tree_of("refs/heads/#{branch}")
      end

      # branch -> the tree that merging it into its trunk gives, conflicts and all.
      def remerge(branches)
        trees = {}
        branches.each_slice(CHUNK) do |group|
          pairs = group.map { "#{trunk_of(it)} refs/heads/#{it}" }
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

      def remerged_tree(branch)
        known = @remerged[branch] || ""
        return known unless known.empty?

        rows = Rows.unpack(Git.out("merge-tree --write-tree #{Git.sh(trunk_of(branch))} #{Branches.ref(branch)}"))
        rows.first || ""
      end
    end
  end
end
