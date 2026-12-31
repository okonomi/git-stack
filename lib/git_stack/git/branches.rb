# frozen_string_literal: true

module GitStack
  class Git
    # The local branches as git has them, whatever git-stack records about them: which
    # exist, how each name is spelled, and how to name one to git.
    class Branches
      # A branch name as an unambiguous rev, shell-quoted. Git resolves `refs/tags/`
      # before `refs/heads/`, so wherever git reads a bare name as a rev, a same-named
      # tag wins -- `restack` once replayed a stack onto the tag's commit (#96).
      #
      # Not for an argument that names a branch to check out or update (`checkout`,
      # `checkout -b`, `branch -D`, `rebase`'s trailing branch). Those already prefer
      # `refs/heads/`, and `git rebase <upstream> refs/heads/<branch>` detaches HEAD and
      # leaves the branch where it was. Each such site says so where it sits.
      #
      # Only the name is quoted: `refs/heads/` has no shell metacharacters.
      def self.ref(name)
        "refs/heads/#{Git.sh(name)}"
      end

      # The spelling git stores for `name`, matched case-insensitively, or "" when no
      # branch folds to it. Only for names git handed us (HEAD, `origin/HEAD`), which the
      # user cannot correct. A name the user typed must match exactly, or a typo in
      # `init Main` would be silently accepted (#101).
      #
      # Not `--ignore-case`: it folds ASCII only (`feat-Ä` misses `feat-ä`) and defeats
      # the ref-prefix optimisation. `String#downcase` folds Unicode, as the filesystem
      # did.
      #
      # Callers skip an empty `name`: the exact check on "" lists every branch, twice.
      def self.stored_name(name)
        return name if exist?(name)

        folded = name.downcase
        stored = names.find { |branch| branch.downcase == folded }
        stored.nil? ? "" : stored
      end

      # True when git would refuse to create `name`. Deliberately loose: on a
      # case-insensitive filesystem `Main` is taken beside `main`, as git itself says.
      # A name read back from config needs the exact answer, `exist?` (#101).
      def self.name_taken?(name)
        Git.ok?("show-ref --verify --quiet #{ref(name)}")
      end

      # True when `name` is exactly a branch git has -- for a name read from config and
      # compared or written back as one (#101). One `git` call per name; for a whole
      # list use `all`.
      #
      # `for-each-ref`, not `show-ref --verify`, which inherits the filesystem's case
      # folding. Its pattern also matches one level down (`feat` finds `feat/sub`),
      # hence the exact-line test; git's D/F rule makes that line the only one when
      # present.
      def self.exist?(name)
        rows = Git.out("for-each-ref --format='%(refname)' #{ref(name)}")
        Rows.unpack(rows).include?("refs/heads/#{name}")
      end

      def self.all
        Set.new(names)
      end

      # Every local branch name. `%(refname)` stripped here, not `%(refname:short)`,
      # which answers `heads/<name>` when a tag shares the name.
      #
      # Also exposed as an Array for `stored_name`, which has to search it:
      # `Set#find` is on Spinel's poly path and would widen every caller.
      def self.names
        out = Git.out!("for-each-ref --format='%(refname)' refs/heads/")
        Rows.unpack(out).map { |name| name.delete_prefix("refs/heads/") }
      end

      # A full ref as the user would type it: `main`, `origin/main`.
      def self.label(ref)
        return ref.delete_prefix("refs/heads/") if ref.start_with?("refs/heads/")

        ref.delete_prefix("refs/remotes/")
      end
    end
  end
end
