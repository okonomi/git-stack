# frozen_string_literal: true

module GitStack
  class Git
    # What git is given to mean one commit: a full ref, a SHA, or either with a suffix such
    # as `^{tree}`. Never a bare branch name, which git reads as the tag when one shares it
    # (#96).
    #
    # Its own class so that a branch's name passed for one shows in the RBS. Comparing it
    # with a String, or looking it up among them, is silently false: use `spec`.
    #
    # Lists and Hashes hold the `spec`, as objects in them widen to untyped under Spinel.
    class Rev
      attr_reader :spec

      class << self
        # The tip of the local branch `name`.
        def branch(name) = new(Branches.ref(name))
      end

      def initialize(spec)
        @spec = spec
      end

      # A full ref as the user would type it: `main`, `origin/main`.
      def label
        return @spec.delete_prefix("refs/heads/") if @spec.start_with?("refs/heads/")

        @spec.delete_prefix("refs/remotes/")
      end
    end
  end
end
