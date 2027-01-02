# frozen_string_literal: true

module GitStack
  # Why a command cannot go on, in words for the user. `Cli` prints it and exits with 1.
  class Error < StandardError
  end
end
