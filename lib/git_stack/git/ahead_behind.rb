# frozen_string_literal: true

module GitStack
  class Git
    # How many commits a branch and its parent each have that the other lacks: for one
    # pair (`of`), or for many in one `for-each-ref` (`batch`), which
    # `Stack::Snapshot` uses.
    class AheadBehind
      # Branches per batched `for-each-ref`. Not smaller: each batch is a git process
      # whose fixed cost grows with the repository. Not unbounded: every row carries a
      # column for each parent in the batch, so the readback parses CHUNK^2 fields.
      CHUNK = 128

      # The distinct parent refs in `group`, packed, one per `%(ahead-behind:)` column.
      # `uniq` keeps first-occurrence order, which `columns` reads back as column
      # numbers.
      def self.bases(group)
        Rows.pack(Rows.unpack(group).map { |pl| Rows.tail(pl) }.reject { |parent| parent.empty? }.uniq)
      end

      # `group`'s branches as the batch's ref arguments.
      def self.refs(group)
        branches = Rows.unpack(group).map { |pl| Rows.head(pl) }.reject { |branch| branch.empty? }
        branches.map { |branch| " #{Branches.ref(branch)}" }.join("")
      end

      # branch -> the for-each-ref column holding its counts, built once per batch.
      #
      # `bases` is split raw, not through `Rows.unpack`: its only producer already
      # drops empties, and `batch` has to split it identically.
      def self.columns(group, bases)
        parent_col = {}
        bases.split("\n").each_with_index do |b, col|
          parent_col[b] = col
        end

        cols = {}
        Rows.unpack(group).each do |pl|
          branch = Rows.head(pl)
          next if branch.empty?

          col = parent_col[Rows.tail(pl)]
          cols[branch] = col unless col.nil?
        end
        cols
      end

      # One batch's output as "<branch>\t<behind>\t<ahead>" lines. Each row is
      # "<refname>\t<col0>\t<col1>..."; `cols` says which column is the branch's own.
      def self.readback(output, cols)
        result = ""
        output.split("\n").each do |row|
          branch = Rows.head(row).delete_prefix("refs/heads/")
          next if branch.empty?

          idx = cols[branch]
          next if idx.nil?

          col = Rows.tail(row).split("\t")[idx]
          next if col.nil? || col.empty?

          # The atom prints "<ahead> <behind>"; callers want [behind, ahead].
          ab = col.split(" ")
          next if ab.length != 2

          result = "#{result}#{branch}\t#{ab[1].to_i}\t#{ab[0].to_i}\n"
        end
        result
      end

      # One batch of `Stack::Snapshot#scan_ahead_behind`: a `for-each-ref` over up to
      # CHUNK branches, one `%(ahead-behind:)` atom per distinct parent. Empty on git
      # < 2.41, where the atom fails and `tree` falls back per node.
      def self.batch(group)
        refs = AheadBehind.refs(group)
        return "" if refs.empty?

        bases = AheadBehind.bases(group)
        # Each base is already a full ref (see `Stack::TrunkRefs#ref_of`), left
        # unquoted: the atom sits inside `fmt`, which is `Git.sh`-quoted whole, so
        # inner quotes would nest and break it.
        atoms = bases.split("\n").map { |b| "\t%(ahead-behind:#{b})" }
        fmt = "%(refname)#{atoms.join("")}"

        out = Git.out("for-each-ref --format=#{Git.sh(fmt)}#{refs}")
        readback(out, columns(group, bases))
      end

      # name -> "<behind>\t<ahead>", parsed once so each node's lookup is O(1). Packed
      # rather than Array[Integer] values, which Spinel widens (see Rows.pack).
      def self.index(ab)
        index = {}
        Rows.unpack(ab).each do |line|
          fields = line.split("\t")
          next if fields.length != 3

          index[fields[0]] = "#{fields[1]}\t#{fields[2]}"
        end
        index
      end

      # [behind, ahead] of `branch` relative to `onto`, a full ref (see
      # `Stack::TrunkRefs#ref_of`).
      # The per-branch form, for `restack` and for `tree` on a git without the batched
      # atom (see `Stack::Snapshot#scan_ahead_behind`).
      def self.of(onto, branch)
        out = Git.out("rev-list --left-right --count #{Git.sh(onto)}...#{Branches.ref(branch)}")
        parts = out.split("\t")
        return [0, 0] if parts.length != 2

        [parts[0].to_i, parts[1].to_i]
      end
    end
  end
end
