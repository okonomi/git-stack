# frozen_string_literal: true

module GitStack
  module Commands
    # The parent of every command. It lends them what `Output` prints with, under
    # short names, and nothing else: any other function is called with the name it
    # belongs to in front, so what a command relies on shows at the call.
    #
    # A subclass reads its arguments in `initialize` and does everything else from
    # `run`.
    class Command
      # For the commands that take no arguments.
      def initialize(_args)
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

      def bold(text)
        Output.bold(text)
      end

      def green(text)
        Output.green(text)
      end

      def cyan(text)
        Output.cyan(text)
      end

      def yellow(text)
        Output.yellow(text)
      end

      def dim(text)
        Output.dim(text)
      end
    end
  end
end
