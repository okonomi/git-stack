# frozen_string_literal: true

module GitStack
  class Git
    # Questions about commits. Each rev is a full ref or a SHA: git reads a bare branch
    # name as the tag when one shares it (see `Branches.ref`).
    class Commits
      # For `log`, which otherwise prints a message in the encoding of the user's settings.
      UTF8 = "--encoding=UTF-8"
      private_constant :UTF8

      class << self
        # The commit `rev` is at, or "" when there is no such rev.
        def sha_of(rev)
          Git.out("rev-parse --verify --quiet #{Git.sh(rev)}")
        end

        # How many commits `rev` has that none of `known` does, or -1 when one of them
        # does not exist.
        def count_beyond(rev, known)
          out = Git.out_or_empty("rev-list --count #{Git.sh(rev)} --not #{known.map { Git.sh(it) }.join(" ")}")
          out.empty? ? -1 : out.to_i
        end

        # The subjects of the commits `rev` has over `known`, oldest first.
        def subjects(rev, known)
          Rows.unpack(Git.out("log #{UTF8} --reverse --format=%s #{Git.sh("#{known}..#{rev}")}"))
        end

        # The message of the commit at `rev` without its subject, trailers and all.
        def body(rev) = Git.out("log #{UTF8} -1 --format=%b #{Git.sh(rev)}")

        # The trailer lines of that message. Which lines are trailers is git's call, as it
        # counts only a last paragraph made of them.
        def trailers(rev)
          Rows.unpack(Git.out("log #{UTF8} -1 --format='%(trailers:only,unfold)' #{Git.sh(rev)}"))
        end

        # Whether `commit` is `of` or one of its ancestors.
        def ancestor?(commit, of)
          Git.ok?("merge-base --is-ancestor #{Git.sh(commit)} #{Git.sh(of)}")
        end

        # Where the histories of two revs part, or "" when they share none.
        def merge_base(one, other)
          Git.out("merge-base #{Git.sh(one)} #{Git.sh(other)}")
        end

        # How many commits back from `rev` the history of `line` itself begins, leaving out
        # what merges brought into either, or -1 when it is never reached.
        def steps_to_line(rev, line)
          own = Set.new(first_parents(line))
          first_parents(rev).index { own.include?(it) } || -1
        end

        # The tree that merging `theirs` into `ours` gives, conflicts and all, or "".
        #
        # git fails before 2.38, which has no `--write-tree`, and for unrelated histories.
        def merged_tree(ours, theirs)
          rows = Rows.unpack(Git.out_or_empty("merge-tree --write-tree #{Git.sh(ours)} #{Git.sh(theirs)}"))
          rows.first || ""
        end

        private

        # `rev` and the commits before it, newest first, by the first parent of each.
        def first_parents(rev) = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(rev)}"))
      end
    end
  end
end
