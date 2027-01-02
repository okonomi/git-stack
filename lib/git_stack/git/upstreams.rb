# frozen_string_literal: true

module GitStack
  class Git
    # The upstreams of some branches, as configured: one may never have been fetched.
    class Upstreams
      class << self
        def load(branches)
          # Without a pattern, git would list every ref.
          return new([]) if branches.empty?

          # Not `<branch>@{upstream}`, which a tag named after the branch makes ambiguous
          # (#96).
          patterns = branches.map { " #{Git.sh(Branches.ref(it))}" }.join
          out = Git.out("for-each-ref --format='%(refname)%09%(upstream)%09%(upstream:remotename)'#{patterns}")
          # A pattern also matches a level down (`main` finds `main/x`), hence the
          # exact-name test.
          rows = Rows.unpack(out).map { |row| row.delete_prefix("refs/heads/") }
          new(rows.select { |row| branches.include?(Rows.field(row, 0)) && !Rows.field(row, 1).empty? })
        end
      end

      # `rows` are "<branch>\t<upstream ref>\t<remote>".
      def initialize(rows)
        @rows = rows
      end

      # The branches that have one.
      def branches = @rows.map { |row| Rows.field(row, 0) }

      # The full ref of `branch`'s upstream, or "".
      def ref_of(branch)
        row = @rows.find { Rows.field(it, 0) == branch }
        row.nil? ? "" : Rows.field(row, 1)
      end

      # The remotes they are on, each once. "." is this repository.
      def remotes
        @rows.map { |row| Rows.field(row, 2) }.reject { it.empty? || it == "." }.uniq
      end
    end
  end
end
