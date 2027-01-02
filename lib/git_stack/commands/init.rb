# frozen_string_literal: true

module GitStack
  module Commands
    # Set the whole trunk list; `plant`/`fell` edit it one name at a time.
    class Init < Command
      def initialize(args)
        super
        @names = args
      end

      def max_operands = -1

      def run
        if @names.empty?
          list_trunks
        else
          replace_trunks!
        end
        nil
      end

      private

      # Unlike `Stack::Trunks.summary`, registers a detection: recording the trunk is
      # `init`'s job.
      def list_trunks
        info "trunk(s): #{Stack::Trunks.load.names.join(", ")}"
        nil
      end

      def replace_trunks!
        # Exact stored names: a loose match would let `init main Main` store one branch
        # as two trunks.
        refs = Git::Branches.all
        @names.each do |name|
          raise Error, "branch '#{name}' does not exist" unless refs.include?(name)

          Stack::Anchors.refuse_trunk!(name)
        end
        Stack::Trunks.check_repeats!(@names)

        Stack::Trunks.register_only(@names)
        info "trunk set to #{@names.join(", ")}"
        nil
      end
    end
  end
end
