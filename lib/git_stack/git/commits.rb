# frozen_string_literal: true

module GitStack
  class Git
    # Questions about commits. Each rev is a full ref or a SHA: git reads a bare branch
    # name as the tag when one shares it (see `Branches.ref`).
    class Commits
      class << self
        # The commit `rev` is at, or "" when there is no such rev.
        def sha_of(rev)
          Git.out("rev-parse --verify --quiet #{Git.sh(rev)}")
        end

        # How many commits `rev` has that none of `known` does, or -1 when one of them
        # does not exist.
        def count_beyond(rev, known)
          out = Git.out("rev-list --count #{Git.sh(rev)} --not #{known.map { Git.sh(it) }.join(" ")}")
          out.empty? ? -1 : out.to_i
        end

        # Whether `commit` is `of` or one of its ancestors.
        def ancestor?(commit, of)
          Git.ok?("merge-base --is-ancestor #{Git.sh(commit)} #{Git.sh(of)}")
        end

        # Where the histories of two revs part, or "" when they share none.
        def merge_base(one, other)
          Git.out("merge-base #{Git.sh(one)} #{Git.sh(other)}")
        end
      end
    end
  end
end
