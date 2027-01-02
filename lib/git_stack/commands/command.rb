# frozen_string_literal: true

module GitStack
  module Commands
    # The parent of every command. It lends them the methods of `Output` and `Color`,
    # and nothing else, so that what a command relies on shows at the call.
    #
    # A subclass reads its arguments in `initialize` and does everything else from
    # `run`. Call `check_and_run` from outside: `run` alone skips the checks.
    class Command
      def initialize(args)
        @args = args
      end

      # How many operands the command takes; -1 for any number.
      def max_operands = 0

      # Whether it takes `flag`, one of `Cli::COMMAND_FLAGS`.
      def accepts?(_flag) = false

      def needs_repo? = true

      def check_and_run
        # Before `Git.require_repo`: a bad command line is wrong in any directory.
        check_args!
        if needs_repo?
          Git.require_repo
          Stack::Anchors.prune_vanished
        end
        run
        nil
      end

      private

      def info(msg)
        Output.info(msg)
        nil
      end

      def warning(msg)
        Output.warning(msg)
        nil
      end

      def die(msg)
        Output.die(msg)
        nil
      end

      def bold(text) = Color.bold(text)
      def green(text) = Color.green(text)
      def cyan(text) = Color.cyan(text)
      def yellow(text) = Color.yellow(text)
      def dim(text) = Color.dim(text)

      # As `help` lists it, whichever alias was typed.
      def name = self.class.name.split("::").last.downcase

      # An extra operand, or another command's flag, would otherwise be ignored in
      # silence.
      def check_args!
        foreign = @args.find { it.start_with?("-") && !accepts?(it) }
        die("invalid option: #{foreign}") unless foreign.nil?

        max = max_operands
        return if max < 0 || @args.count { Operands.operand?(it) } <= max

        die("'#{name}' takes no arguments") if max == 0
        die("'#{name}' takes at most #{max == 1 ? "one argument" : "#{max} arguments"}")
        nil
      end
    end
  end
end
