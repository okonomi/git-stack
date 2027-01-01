# frozen_string_literal: true

module GitStack
  # What the user is told on stderr. A command's answer goes to stdout, with `puts`.
  class Output
    class << self
      def info(msg)
        warn msg
      end

      def die(msg)
        warn "#{Color.red("error:")} #{msg}"
        exit 1
      end
    end
  end
end
