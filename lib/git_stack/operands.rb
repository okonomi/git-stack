# frozen_string_literal: true

module GitStack
  # Reading a command's arguments, flags and operands mixed as they were typed.
  class Operands
    class << self
      def arg0(args)
        args.first || ""
      end

      def flag?(args, flag) = args.include?(flag)

      # The first operand, or "". Not named `first`: Spinel then types it by every
      # `first` in the program, and it widens to untyped.
      def first_operand(args) = args.find { operand?(it) } || ""

      # Shared with `Commands::Command#check_args!`, so a command line is never rejected
      # for an argument the command would not read. "" names no branch.
      def operand?(arg) = !arg.empty? && !arg.start_with?("-")
    end
  end
end
