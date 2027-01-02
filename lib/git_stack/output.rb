# frozen_string_literal: true

module GitStack
  # What the user is told on stderr. A command's answer goes to stdout, with `puts`.
  class Output
    # On by being set at all, even to "", as NO_COLOR is.
    DEBUG = !ENV["GIT_STACK_DEBUG"].nil?
    private_constant :DEBUG

    class << self
      # `command` is one about to run, without the redirections around it. Every place
      # that runs git or gh calls this.
      def debug(command)
        warn "#{Color.dim("debug:")} #{command}" if DEBUG
      end

      def info(msg)
        warn msg
      end

      # Not named `warn`, which is what prints here.
      def warning(msg)
        info "warning: #{msg}"
      end

      def die(msg)
        warn "#{Color.red("error:")} #{msg}"
        exit 1
      end
    end
  end
end
