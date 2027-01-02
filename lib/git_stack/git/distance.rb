# frozen_string_literal: true

module GitStack
  class Git
    # How many commits a branch lacks of a ref's, and how many it has beyond them, as of
    # when it was measured.
    class Distance
      attr_reader :behind, :ahead

      class << self
        # How far `branch` is from `onto`, a full ref. None when git cannot tell.
        def between(onto, branch)
          out = Git.out("rev-list --left-right --count #{Git.sh(onto)}...#{Git.sh(Branches.ref(branch))}")
          behind, ahead = out.split("\t")
          new(behind.to_i, ahead.to_i)
        end
      end

      def initialize(behind, ahead)
        @behind = behind
        @ahead = ahead
      end
    end
  end
end
