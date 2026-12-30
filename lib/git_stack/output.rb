# frozen_string_literal: true

# --- output helpers ---------------------------------------------------------

# Callers name the intent (`green(name)`, `bold("USAGE")`); only `paint` spells an
# escape code, its reset, or the colour-off case.

# Per the NO_COLOR spec (https://no-color.org/), the variable's mere presence --
# even as an empty string -- disables colour.
def color_enabled?
  return false unless ENV["NO_COLOR"].nil?

  # `STDOUT`, not `$stdout`: Spinel dispatches `$stdout.tty?` against `unknown`
  # and the binary crashes in a real terminal (c144c70).
  STDOUT.tty?
end

USE_COLOR = color_enabled?

# `code` is an SGR parameter such as "32" or "1".
def paint(code, text)
  return text unless USE_COLOR

  "\033[#{code}m#{text}\033[0m"
end

def bold(text)
  paint("1", text)
end

def dim(text)
  paint("2", text)
end

def green(text)
  paint("32", text)
end

def yellow(text)
  paint("33", text)
end

def cyan(text)
  paint("36", text)
end

def red(text)
  paint("31", text)
end

def die(msg)
  $stderr.puts "#{red("error:")} #{msg}"
  exit 1
end

def info(msg)
  $stderr.puts msg
end
