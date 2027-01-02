# frozen_string_literal: true

module GitStack
  module Commands
    # What is registered, for the commands that list it when run without arguments.
    class Lists
      class << self
        # Registers none: merely looking would turn the next `plant my-base` into "main
        # and my-base".
        #
        # Live configured trunks, else detection: `Stack::Trunks.load` and `Fell` follow
        # the same rule and nothing couples the three, so change them together.
        def trunks
          live = Stack::Trunks.live(Stack::Trunks.configured)
          unless live.empty?
            Output.info "trunk(s): #{live.join(", ")}"
            return
          end

          detected = Stack::Trunks.detect_or_empty
          if detected.empty?
            Output.info "no trunk registered, and none to detect; run '#{PROG} init <branch>' or '#{PROG} plant <branch>'"
          else
            Output.info "trunk(s): #{detected} (auto-detected, not registered)"
          end
          nil
        end

        def anchors
          registered = Stack::Anchors.configured
          Output.info(registered.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{registered.join(", ")}")
          nil
        end
      end
    end
  end
end
