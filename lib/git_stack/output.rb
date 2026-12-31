# frozen_string_literal: true

module GitStack
  # What the user is told on stderr, and the colours for it and for stdout.
  #
  # Callers name the intent (`green(name)`, `bold("USAGE")`); only `paint` spells an
  # escape code, its reset, or the colour-off case.
  class Output
    # Per the NO_COLOR spec (https://no-color.org/), the variable's mere presence --
    # even as an empty string -- disables colour.
    def self.color_enabled?
      return false unless ENV["NO_COLOR"].nil?

      # `STDOUT`, not `$stdout`: Spinel dispatches `$stdout.tty?` against `unknown`
      # and the binary crashes in a real terminal (c144c70).
      STDOUT.tty?
    end

    USE_COLOR = color_enabled?

    # `code` is an SGR parameter such as "32" or "1".
    def self.paint(code, text)
      return text unless USE_COLOR

      "\033[#{code}m#{text}\033[0m"
    end

    def self.bold(text)
      paint("1", text)
    end

    def self.dim(text)
      paint("2", text)
    end

    def self.green(text)
      paint("32", text)
    end

    def self.yellow(text)
      paint("33", text)
    end

    def self.cyan(text)
      paint("36", text)
    end

    def self.red(text)
      paint("31", text)
    end

    def self.die(msg)
      $stderr.puts "#{red("error:")} #{msg}"
      exit 1
    end

    def self.info(msg)
      $stderr.puts msg
    end
  end
end
