# frozen_string_literal: true

module GitStack
  class Git
    # What a rebase of a branch onto a ref depends on: how far the two are apart, and
    # where the base its own commits start from lies.
    class RebaseCheck
      # `tip` is the commit `onto` is at.
      attr_reader :behind, :ahead, :tip

      class << self
        # `onto` is a full ref, and `base` a commit, or "" when none is known.
        def load(branch, onto, base)
          rows = ask_at_once(branch, onto, base)
          mine = rows.find { Rows.field(it, 0) == "refs/heads/#{branch}" } || ""
          theirs = rows.find { Rows.field(it, 0) == onto } || ""
          return ask_apart(branch, onto, base) if mine.empty? || theirs.empty?

          # The atom prints "<ahead> <behind>".
          ahead, behind = Rows.field(mine, 2).split
          new(behind.to_i, ahead.to_i, Rows.field(theirs, 1),
              in_branch: contains?(mine), in_onto: contains?(theirs))
        end

        private

        # No rows when git is older than 2.41, or does not know `base`.
        def ask_at_once(branch, onto, base)
          start = base.empty? ? onto : base
          format = "%(refname)%09%(objectname)%09%(ahead-behind:#{onto})%09%(ahead-behind:#{start})"
          Rows.unpack(Git.out("for-each-ref --format=#{Git.sh(format)} #{Branches.ref(branch)} #{Git.sh(onto)}"))
        end

        # Whether the ref `row` is about has the base in its history: it lacks nothing of
        # the base's.
        def contains?(row) = Rows.field(row, 3).end_with?(" 0")

        def ask_apart(branch, onto, base)
          behind, ahead = AheadBehind.of(onto, branch)
          known = !base.empty? && Git.ok?("rev-parse --verify --quiet #{Git.sh("#{base}^{commit}")}")
          new(behind, ahead, Git.out("rev-parse #{Git.sh(onto)}"),
              in_branch: known && Git.ancestor?(Git.sh(base), Branches.ref(branch)),
              in_onto: known && Git.ancestor?(Git.sh(base), Git.sh(onto)))
        end
      end

      def initialize(behind, ahead, tip, in_branch:, in_onto:)
        @behind = behind
        @ahead = ahead
        @tip = tip
        @in_branch = in_branch
        @in_onto = in_onto
      end

      def base_in_branch? = @in_branch
      def base_in_onto? = @in_onto
    end
  end
end
