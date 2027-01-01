# frozen_string_literal: true

module GitStack
  module Stack
    # Branches that are to agree on a setting of their stack. git config has no place for
    # a stack, so its anchor and its mode are recorded on each of its branches.
    class Members
      def initialize(names)
        @names = names
      end

      # Both pick the branches to change before the first write, after which each read
      # would ask git again. "" removes the setting.

      def record_anchor(anchor)
        @names.reject { Branch.new(it).recorded?("stackAnchor", anchor) }.each do |name|
          branch = Branch.new(name)
          anchor.empty? ? branch.clear_anchor : branch.set_anchor(anchor)
        end
        nil
      end

      def record_mode(mode)
        @names.reject { Branch.new(it).recorded?("stackSync", mode) }.each do |name|
          branch = Branch.new(name)
          mode.empty? ? branch.clear_sync_mode : branch.set_sync_mode(mode)
        end
        nil
      end
    end
  end
end
