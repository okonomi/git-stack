# frozen_string_literal: true

module GitStack
  class Git
    # How much of a commit's history a ref has, however it was merged. For a branch that
    # was deleted, of which only its last commit is known; `MergeCheck` is for those that
    # are there.
    class LandedHistory
      class << self
        # The newest commit, from `commit` down, up to which `ref` has every change, or ""
        # when there is none that `ref` lacks itself.
        def newest(commit, ref)
          line = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(ref.spec)}..#{Git.sh(commit)}"))
          return commit if line.empty?

          picked = last_picked(commit, ref)
          tree = Commits.sha_of(Rev.new("#{ref.spec}^{tree}"))
          # The second is a squash merge: merging the commit again would change nothing.
          line.find { it == picked || Commits.merged_tree(ref, Rev.new(it)) == tree } || ""
        end

        private

        # The last of the commits over `ref`, oldest first, before one whose patch `ref`
        # does not have.
        def last_picked(commit, ref)
          last = ""
          Rows.unpack(Git.out("cherry #{Git.sh(ref.spec)} #{Git.sh(commit)}")).each do |row|
            return last unless row.start_with?("- ")

            last = row.delete_prefix("- ")
          end
          last
        end
      end
    end
  end
end
