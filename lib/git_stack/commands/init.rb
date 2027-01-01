# frozen_string_literal: true

module GitStack
  module Commands
    # Set the whole trunk list; `plant`/`fell` edit it one name at a time.
    class Init < Command
      def initialize(args)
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

      # Unlike `Stack::Trunks.report`, registers a detection: recording the trunk is
      # `init`'s job.
      def list_trunks
        info "trunk(s): #{Stack::Trunks.load.names.join(", ")}"
        nil
      end

      def replace_trunks!
        # Exact stored names (see `Git::Branches.exist?`): a loose match would
        # let `init main Main` store one branch as two trunks. Not deduped by commit
        # either, since `Stack::Trunks#containing` supports trunks at the same commit.
        refs = Git::Branches.all
        @names.each do |name|
          die("branch '#{name}' does not exist") unless refs.include?(name)
        end
        Stack::Trunks.check_repeats!(@names)

        Stack::Trunks.save(@names)
        info "trunk set to #{@names.join(", ")}"
        nil
      end
    end
  end
end
