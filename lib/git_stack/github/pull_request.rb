# frozen_string_literal: true

module GitStack
  class Github
    # An open pull request as GitHub described it, or the lack of one.
    class PullRequest
      # All are text, "" when there is no pull request. `base` is a branch name, and
      # `stack` the number of the GitHub stack it is in, or "".
      attr_reader :number, :base, :stack

      def initialize(number, base, stack)
        @number = number
        @base = base
        @stack = stack
      end

      def missing? = @number.empty?
    end
  end
end
