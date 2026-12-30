# frozen_string_literal: true

module GitStack
  # --- subcommands ------------------------------------------------------------

  def self.arg0(args)
    args.empty? ? "" : args[0]
  end

  # Command-level flags arrive mixed in with the operands (see COMMAND_FLAGS).
  def self.has_flag?(args, flag)
    args.include?(flag)
  end

  # The first operand or "", wherever a flag sits -- so `drop --delete` still falls
  # back to the current branch.
  def self.first_operand(args)
    name = args.find { |a| operand?(a) }
    name.nil? ? "" : name
  end

  # The one definition of a positional, shared with `validate_args!` so a command
  # line is never rejected for an argument the command would not read. `""` names
  # no branch.
  def self.operand?(arg)
    !arg.empty? && !arg.start_with?("-")
  end
end
