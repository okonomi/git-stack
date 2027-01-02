# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister trunks. The branches stay, and stacks on them are drawn as detached
    # roots. Felling the last one leaves the key unset, so the next command
    # auto-detects.
    #
    # Reads `Stack::Trunks.configured`, so a dead name can be felled too: when it is the
    # only one and nothing is detectable, `Stack::Trunks.load` raises before it can prune
    # it.
    class Fell < Command
      def initialize(args)
        super
        @names = args
      end

      def max_operands = -1

      def run
        return info(Stack::Trunks.summary) if @names.empty?

        # The removal works on the live names: a remainder of only dead ones would read
        # as empty, and the next command would re-detect the branch just felled.
        live = Stack::Trunks.live(Stack::Trunks.configured)
        trunks = Stack::Trunks.configured
        # With no live configured trunk, the trunk in force is a detection.
        detected = live.empty? ? Stack::Trunks.detect_or_empty : ""
        refuse_unregistered!(trunks, detected)
        Stack::Trunks.check_repeats!(@names)

        # Order kept, so felling the primary promotes the next name.
        left = live.reject { @names.include?(it) }
        Stack::Trunks.unregister(trunks.reject { left.include?(it) })
        if left.empty?
          # Detection reads refs only, never `stack.trunk`, so `detected` is still right
          # when it was asked.
          report_none_left(live.empty? ? detected : Stack::Trunks.detect_or_empty)
        else
          info "felled #{green(@names.join(", "))}; trunk(s): #{left.join(", ")}"
        end
        nil
      end

      private

      def refuse_unregistered!(trunks, detected)
        @names.each do |name|
          next if trunks.include?(name)

          # An unset key is what asks for detection, so "removing" the detected trunk
          # would change nothing. Point at registering the one wanted instead.
          if !detected.empty? && name == detected
            raise Error, "'#{name}' is auto-detected, not registered; run '#{PROG} init <branch>' or '#{PROG} plant <branch>' to register the trunk you want"
          end

          raise Error, "'#{name}' is not a trunk"
        end
        nil
      end

      def report_none_left(now)
        felled = green(@names.join(", "))
        if now.empty?
          info "felled #{felled}; no trunk left, and none to detect -- the next command will ask for '#{PROG} init <branch>'"
        else
          info "felled #{felled}; no trunk left -- the next command will auto-detect #{cyan(now)}"
        end
        nil
      end
    end
  end
end
