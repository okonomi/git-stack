# frozen_string_literal: true

module GitStack
  # Reading a command's arguments, flags and operands mixed as they were typed.
  class Operands
    def self.arg0(args)
      args.empty? ? "" : args[0]
    end

    # Command-level flags arrive mixed in with the operands (see `Cli::COMMAND_FLAGS`).
    def self.flag?(args, flag)
      args.include?(flag)
    end

    # The first operand or "", wherever a flag sits -- so `drop --delete` still falls
    # back to the current branch.
    #
    # Not `first`: Spinel then types it by every `first` in the program, and it widens
    # to untyped.
    def self.first_operand(args)
      name = args.find { |a| operand?(a) }
      name.nil? ? "" : name
    end

    # The one definition of a positional, shared with `Cli#validate_args!` so a command
    # line is never rejected for an argument the command would not read. `""` names
    # no branch.
    def self.operand?(arg)
      !arg.empty? && !arg.start_with?("-")
    end
  end
end
