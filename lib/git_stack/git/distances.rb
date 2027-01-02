# frozen_string_literal: true

module GitStack
  class Git
    # How far each of some branches was from the ref it goes onto, measured together.
    #
    # Hands out one `Distance` at a time: kept in a Hash, they widen to untyped under
    # Spinel.
    class Distances
      # Branches per batched `for-each-ref`. Fewer costs more git processes; more costs
      # a column for every ref in every row.
      CHUNK = 128
      private_constant :CHUNK

      class << self
        # `onto` is branch -> full ref, and may have more than `branches`.
        def load(branches, onto) = new(onto, measure(branches, onto))

        private

        # branch -> "<ahead> <behind>", as git prints it. A branch git gave no counts for
        # is left out, which is all of them on git < 2.41.
        def measure(branches, onto)
          counts = {}
          branches.each_slice(CHUNK) do |group|
            refs = group.map { onto[it] || "" }.uniq
            rows(group, refs).each do |row|
              branch = Rows.head(row).delete_prefix("refs/heads/")
              column = refs.index(onto[branch] || "")
              next if column.nil?

              count = Rows.field(row, column + 1)
              counts[branch] = count if count.include?(" ")
            end
          end
          counts
        end

        # "<refname>\t<column 0>\t<column 1>..." rows, with a column for each of `refs`.
        def rows(group, refs)
          # Unquoted, as `format` is quoted whole.
          atoms = refs.map { "\t%(ahead-behind:#{it})" }
          format = "%(refname)#{atoms.join}"
          branches = group.map { " #{Git.sh(Branches.ref(it))}" }
          # Fails on git < 2.41, which has no `ahead-behind`, and when a ref is gone.
          Rows.unpack(Git.out_or_empty("for-each-ref --format=#{Git.sh(format)}#{branches.join}"))
        end
      end

      def initialize(onto, counts)
        @onto = onto
        @counts = counts
      end

      def measured?(branch) = @counts.key?(branch)

      # Whether git measured none of them, being too old.
      def unmeasured? = @counts.empty?

      # How far `branch` is from `ref`, asking git if that was not what was measured.
      def between(ref, branch)
        return Distance.between(ref, branch) unless measured?(branch) && @onto[branch] == ref.spec

        ahead, behind = (@counts[branch] || "").split
        Distance.new(behind.to_i, ahead.to_i)
      end
    end
  end
end
