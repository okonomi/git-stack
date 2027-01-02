# frozen_string_literal: true

module GitStack
  class Git
    # What a rebase of a branch onto a ref depends on: how far the two are apart, and
    # where the base its own commits start from lies.
    class RebaseCheck
      # `tip` is the commit `onto` is at.
      attr_reader :behind, :ahead, :tip

      class << self
        # `base` is a commit, or "" when none is known.
        def load(branch, onto, base)
          rows = ask_at_once(branch, onto, base)
          mine = rows.find { Rows.field(it, 0) == Branches.ref(branch) } || ""
          theirs = rows.find { Rows.field(it, 0) == onto.spec } || ""
          return ask_apart(branch, onto, base) if mine.empty? || theirs.empty?

          # The atom prints "<ahead> <behind>".
          ahead, behind = Rows.field(mine, 2).split
          new(behind.to_i, ahead.to_i, Rows.field(theirs, 1),
              in_branch: contains?(mine), in_onto: contains?(theirs))
        end

        private

        # No rows when git is older than 2.41, or does not know `base`.
        def ask_at_once(branch, onto, base)
          start = base.empty? ? onto.spec : base
          format = "%(refname)%09%(objectname)%09%(ahead-behind:#{onto.spec})%09%(ahead-behind:#{start})"
          Rows.unpack(Git.out_or_empty("for-each-ref --format=#{Git.sh(format)} #{Git.sh(Branches.ref(branch))} #{Git.sh(onto.spec)}"))
        end

        # Whether the ref `row` is about has the base in its history: it lacks nothing of
        # the base's.
        def contains?(row) = Rows.field(row, 3).end_with?(" 0")

        def ask_apart(branch, onto, base)
          distance = Distance.between(onto, branch)
          known = !base.empty? && !Commits.sha_of(Rev.new("#{base}^{commit}")).empty?
          new(distance.behind, distance.ahead, Commits.sha_of(onto),
              in_branch: known && Commits.ancestor?(Rev.new(base), Rev.branch(branch)),
              in_onto: known && Commits.ancestor?(Rev.new(base), onto))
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
