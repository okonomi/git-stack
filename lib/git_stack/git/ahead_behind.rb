# frozen_string_literal: true

module GitStack
  class Git
    # How many commits a branch and its parent each have that the other lacks.
    class AheadBehind
      # Branches per batched `for-each-ref`. Fewer costs more git processes; more costs
      # a column for every parent in every row.
      CHUNK = 128
      private_constant :CHUNK

      class << self
        # branch -> "<behind>\t<ahead>", packed because Spinel widens Array values. A
        # branch git gave no counts for is left out, which is all of them on git < 2.41.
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

        # `of`, out of a `batch` against the same refs if that has it.
        def within(batch, onto, branch)
          packed = batch[branch]
          packed.nil? ? of(onto, branch) : packed.split("\t").map(&:to_i)
        end

        # [behind, ahead] of `branch` relative to `onto`, a full ref.
        def of(onto, branch)
          out = Git.out("rev-list --left-right --count #{Git.sh(onto)}...#{Git.sh(Branches.ref(branch))}")
          parts = out.split("\t")
          return [0, 0] if parts.length != 2

          parts.map(&:to_i)
        end

        private

        # "<refname>\t<col0>\t<col1>..." rows, with a column for each of `bases`.
        def counts(group, bases)
          # Unquoted, as `fmt` is quoted whole.
          atoms = bases.map { "\t%(ahead-behind:#{it})" }
          fmt = "%(refname)#{atoms.join}"
          refs = group.map { " #{Git.sh(Branches.ref(it))}" }
          Rows.unpack(Git.out("for-each-ref --format=#{Git.sh(fmt)}#{refs.join}"))
        end
      end
    end
  end
end
