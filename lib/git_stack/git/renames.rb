# frozen_string_literal: true

module GitStack
  class Git
    # The branches renamed with `git branch -m`, as their reflogs tell.
    class Renames
      class << self
        def load = new(read)

        private

        # old name -> new name. Apart from `load` because a `{}` filled and passed to `new`
        # in one body widens to untyped under Spinel.
        def read
          names = {}
          rows = Git.out("log --walk-reflogs --branches --format=%gs --grep-reflog='^Branch: renamed '")
          Rows.unpack(rows).each do |row|
            # "Branch: renamed refs/heads/<old> to refs/heads/<new>", in every language.
            old, now = row.delete_prefix("Branch: renamed refs/heads/").split(" to refs/heads/")
            names[old || ""] = now || ""
          end
          names
        end
      end

      def initialize(names)
        @names = names
      end

      # What `name` is called after every rename since, or "" if there was none.
      def new_name_of(name)
        now = ""
        seen = {}
        following = @names[name] || ""
        until following.empty? || seen.key?(following)
          now = following
          seen[now] = true
          following = @names[now] || ""
        end
        now
      end
    end
  end
end
