# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister anchors. Their stacks stay, as ordinary stacks on the trunk.
    class Unanchor < Command
      def initialize(args)
        @names = args
        nil
      end

      def run
        anchors = Stack::Anchors.configured
        return Anchor.new(@names).run if @names.empty?

        @names.each do |name|
          die("'#{name}' is not an anchor") unless anchors.include?(name)
        end

        left = anchors.reject { |name| @names.include?(name) }
        Stack::Anchors.save(left)
        @names.each { |name| Stack::Anchors.release(name) }
        gone = green(@names.join(", "))
        info(left.empty? ? "unanchored #{gone}; no anchor left" : "unanchored #{gone}; anchor(s): #{left.join(", ")}")
        nil
      end
    end
  end
end
