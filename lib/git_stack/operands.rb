# frozen_string_literal: true

module GitStack
  # Reading a command's arguments, flags and operands mixed as they were typed.
  class Operands
    class << self
      def arg0(args)
        args.first || ""
      end

      # Command-level flags arrive mixed in with the operands (see `Cli::COMMAND_FLAGS`).
      def flag?(args, flag) = args.include?(flag)

      # The first operand or "", wherever a flag sits -- so `drop --delete` still falls
      # back to the current branch.
      #
      # Not `first`: Spinel then types it by every `first` in the program, and it widens
      # to untyped.
      def first_operand(args) = args.find { operand?(it) } || ""

      # The one definition of a positional, shared with `Commands::Command#check_args!` so
      # a command line is never rejected for an argument the command would not read. `""`
      # names no branch.
      def operand?(arg) = !arg.empty? && !arg.start_with?("-")
    end
  end
end
