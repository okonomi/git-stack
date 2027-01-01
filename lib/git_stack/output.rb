# frozen_string_literal: true

module GitStack
  # What the user is told on stderr, and the colours for it and for stdout.
  #
  # Callers name the intent (`green(name)`, `bold("USAGE")`); only `paint` spells an
  # escape code, its reset, or the colour-off case.
  class Output
    # Per the NO_COLOR spec (https://no-color.org/), the variable's mere presence --
    # even as an empty string -- disables colour.
    #
    # `STDOUT`, not `$stdout`: Spinel dispatches `$stdout.tty?` against `unknown` and
    # the binary crashes in a real terminal (c144c70).
    USE_COLOR = ENV["NO_COLOR"].nil? && STDOUT.tty?
    private_constant :USE_COLOR

    class << self
      # `code` is an SGR parameter such as "32" or "1".
      def paint(code, text)
        return text unless USE_COLOR

        "\033[#{code}m#{text}\033[0m"
      end

      def bold(text) = paint("1", text)
      def dim(text) = paint("2", text)
      def green(text) = paint("32", text)
      def yellow(text) = paint("33", text)
      def cyan(text) = paint("36", text)

      def die(msg)
        warn "#{red("error:")} #{msg}"
        exit 1
      end

      def info(msg)
        warn msg
      end

      private

      def red(text) = paint("31", text)
    end
  end
end
