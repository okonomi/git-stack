# frozen_string_literal: true

module GitStack
  module Commands
    # The parent of every command. It lends them what `Output` prints with, under
    # short names, and nothing else: any other function is called with the name it
    # belongs to in front, so what a command relies on shows at the call.
    #
    # A subclass reads its arguments in `initialize`, does everything else from `run`,
    # and overrides `max_operands`, `accepts?` and `needs_repo?` where it differs.
    class Command
      # For the commands that take no arguments.
      def initialize(_args)
      end

      # How many operands the command takes; -1 for any number.
      def max_operands = 0

      # Whether it takes `flag`, one of `Cli::COMMAND_FLAGS`.
      def accepts?(_flag) = false

      def needs_repo? = true

      # Runs the command, which the user called `name`, unless `args` do not fit it.
      def start(name, args)
        # Before `Git.require_repo`: a bad command line is wrong in any directory.
        check_args!(name, args)
        if needs_repo?
          Git.require_repo
          Stack::Anchors.prune_vanished
        end
        run
        nil
      end

      # Reject what the command would otherwise absorb in silence: an extra operand
      # (`create feat-b oops` ignored `oops`), or a flag of another command. The latter
      # reuses the unknown-option wording, since to the user it is the same mistake.
      def check_args!(name, args)
        foreign = args.find { it.start_with?("-") && !accepts?(it) }
        die("invalid option: #{foreign}") unless foreign.nil?

        max = max_operands
        return if max < 0 || args.count { Operands.operand?(it) } <= max

        die("'#{name}' takes no arguments") if max == 0
        die("'#{name}' takes at most #{max == 1 ? "one argument" : "#{max} arguments"}")
        nil
      end

      def info(msg)
        Output.info(msg)
        nil
      end

      def die(msg)
        Output.die(msg)
        nil
      end

      def bold(text) = Output.bold(text)
      def green(text) = Output.green(text)
      def cyan(text) = Output.cyan(text)
      def yellow(text) = Output.yellow(text)
      def dim(text) = Output.dim(text)
    end
  end
end
