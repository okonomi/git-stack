# frozen_string_literal: true

module GitStack
  class Git
    # The local branches as git has them, whatever git-stack records about them.
    class Branches
      class << self
        # A branch name as an unambiguous rev. Git reads a bare name as
        # the tag when one shares it, and `restack` would replay a stack onto the tag's
        # commit (#96).
        #
        # Not for naming a branch to check out or update: `git rebase <upstream>
        # refs/heads/<branch>` detaches HEAD and leaves the branch where it was.
        def ref(name) = "refs/heads/#{name}"

        # The spelling git stores for `name`, whatever its case, or "". Only for names
        # git handed us (HEAD, `origin/HEAD`): one the user typed must match exactly
        # (#101).
        #
        # Not `--ignore-case`, which folds ASCII only.
        def stored_name(name)
          return name if exist?(name)

          folded = name.downcase
          names.find { |branch| branch.downcase == folded } || ""
        end

        # True when git would refuse to create `name`: on a case-insensitive filesystem
        # `Main` is taken beside `main`. For a name read from config use `exist?`
        # (#101).
        def name_taken?(name) = Git.ok?("show-ref --verify --quiet #{Git.sh(ref(name))}")

        # True when git has exactly `name`. Not `show-ref --verify`, which follows the
        # filesystem's case folding (#101). The pattern also matches `feat/sub` for
        # `feat`, hence the exact-line test.
        def exist?(name)
          rows = Git.out("for-each-ref --format='%(refname)' #{Git.sh(ref(name))}")
          Rows.unpack(rows).include?(ref(name))
        end

        def all = Set.new(names)

        # The writing ones return "" or git's reason.

        # Create `name` and check it out, from the ref `start`, or from HEAD when that is
        # "". `--no-track`: git would make a remote start point its upstream.
        def create(name, start)
          from = start.empty? ? "" : " --no-track #{Git.sh(start)}"
          Git.error("checkout -b #{Git.sh(name)}#{from}")
        end

        # Bare, as `branch -D` only sees branches. It deletes the branch's settings too.
        def force_delete(name) = Git.error("branch -D #{Git.sh(name)}")

        # Move `name`, which no worktree has checked out, from the commit `old` to `new`.
        # It fails rather than clobbers a concurrent move.
        def move(name, new, old)
          Git.error("update-ref #{Git.sh(ref(name))} #{Git.sh(new)} #{Git.sh(old)}")
        end

        # full ref -> the commit it is at, for those of `refs` that exist.
        def tips(refs)
          tips = {}
          return tips if refs.empty?

          rows = Git.out("for-each-ref --format='%(refname)%09%(objectname)' #{refs.map { Git.sh(it) }.join(" ")}")
          Rows.unpack(rows).each { |row| tips[Rows.head(row)] = Rows.tail(row) }
          tips
        end

        # "<branch>\t<upstream ref>\t<remote>" for those of `branches` with an upstream.
        # Not `<branch>@{upstream}`, which a tag named after the branch makes ambiguous
        # (#96).
        def upstream_rows(branches)
          refs = branches.map { " #{Git.sh(ref(it))}" }.join
          out = Git.out("for-each-ref --format='%(refname)%09%(upstream)%09%(upstream:remotename)'#{refs}")
          # The pattern also matches a level down (`main` finds `main/x`), hence the
          # exact-name test.
          Rows.unpack(out).map { |row| row.delete_prefix("refs/heads/") }.select do |row|
            branches.include?(Rows.field(row, 0)) && !Rows.field(row, 1).empty?
          end
        end

        # The branches whose upstream was deleted.
        def upstream_gone
          rows = Rows.unpack(Git.out("for-each-ref --format='%(refname)%09%(upstream:track)' refs/heads/"))
          gone = rows.select { |row| Rows.field(row, 1) == "[gone]" }
          gone.map { |row| Rows.field(row, 0).delete_prefix("refs/heads/") }
        end

        # A full ref as the user would type it: `main`, `origin/main`.
        def label(ref)
          return ref.delete_prefix("refs/heads/") if ref.start_with?("refs/heads/")

          ref.delete_prefix("refs/remotes/")
        end

        private

        # Not `%(refname:short)`, which answers `heads/<name>` when a tag shares the
        # name.
        #
        # An Array for `stored_name` to search: `Set#find` widens under Spinel.
        def names
          out = Git.out!("for-each-ref --format='%(refname)' refs/heads/")
          Rows.unpack(out).map { it.delete_prefix("refs/heads/") }
        end
      end
    end
  end
end
