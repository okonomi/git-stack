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
      private_constant :CHUNK

      class << self
        # branch -> "<behind>\t<ahead>" for each of `branches` against its ref in
        # `parent_refs`. A branch git gave no counts for is left out, which is all of them
        # on git < 2.41: the atom fails there, and `tree` falls back per node.
        #
        # Packed rather than Array[Integer] values, which Spinel widens.
        def batch(branches, parent_refs)
          index = {}
          branches.each_slice(CHUNK) do |group|
            bases = group.map { parent_refs[it] || "" }.uniq
            counts(group, bases).each do |row|
              branch = Rows.head(row).delete_prefix("refs/heads/")
              col = bases.index(parent_refs[branch] || "")
              next if col.nil?

              # The atom prints "<ahead> <behind>"; callers want [behind, ahead].
              ab = Rows.field(row, col + 1).split
              index[branch] = "#{ab[1]}\t#{ab[0]}" if ab.length == 2
            end
          end
          index
        end

        # [behind, ahead] of `branch` relative to `onto`, a full ref (see
        # `Stack::TrunkRefs#ref_of`).
        # The per-branch form, for `restack` and for `tree` on a git without the batched
        # atom (see `batch`).
        def of(onto, branch)
          out = Git.out("rev-list --left-right --count #{Git.sh(onto)}...#{Branches.ref(branch)}")
          parts = out.split("\t")
          return [0, 0] if parts.length != 2

          parts.map(&:to_i)
        end

        private

        # One `for-each-ref` over `group`: "<refname>\t<col0>\t<col1>..." rows, with a
        # column for each of `bases`.
        def counts(group, bases)
          # Each base is already a full ref (see `Stack::TrunkRefs#ref_of`), left
          # unquoted: the atom sits inside `fmt`, which is `Git.sh`-quoted whole, so
          # inner quotes would nest and break it.
          atoms = bases.map { "\t%(ahead-behind:#{it})" }
          fmt = "%(refname)#{atoms.join}"
          refs = group.map { " #{Branches.ref(it)}" }
          Rows.unpack(Git.out("for-each-ref --format=#{Git.sh(fmt)}#{refs.join}"))
        end
      end
    end
  end
end
