# frozen_string_literal: true

module GitStack
  class Github
    # An open pull request as GitHub described it, or the lack of one.
    class PullRequest
      # Both are text, "" when there is no pull request. `base` is a branch name.
      attr_reader :number, :base

      def initialize(number, base)
        @number = number
        @base = base
      end

      def missing? = @number.empty?
    end
  end
end
