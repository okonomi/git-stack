# frozen_string_literal: true

module GitStack
  module Commands
    # The parent of every command. It lends them the functions that print, under
    # their short names, and nothing else: any other module function is called as
    # `GitStack.<name>`, so what a command relies on shows at the call.
    #
    # A subclass reads its arguments in `initialize` and does everything else from
    # `run`.
    class Command
      # For the commands that take no arguments.
      def initialize(_args)
        nil
      end

      def info(msg)
        GitStack.info(msg)
        nil
      end

      def die(msg)
        GitStack.die(msg)
        nil
      end

      def bold(text)
        GitStack.bold(text)
      end

      def green(text)
        GitStack.green(text)
      end

      def cyan(text)
        GitStack.cyan(text)
      end

      def yellow(text)
        GitStack.yellow(text)
      end

      def dim(text)
        GitStack.dim(text)
      end
    end
  end
end
