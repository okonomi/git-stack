# frozen_string_literal: true

module GitStack
  class Github
    # The unmerged pull requests in a GitHub stack, bottom first, as GitHub described them.
    class StackContents
      # The numbers of all of them, then the numbers and the head branches of those that
      # are open.
      attr_reader :numbers, :open_numbers, :open_heads

      def initialize(numbers, open_numbers, open_heads)
        @numbers = numbers
        @open_numbers = open_numbers
        @open_heads = open_heads
      end
    end
  end
end
