# frozen_string_literal: true

module GitStack
  module Stack
    # Branches whose recorded parent was renamed. git moves a branch's own settings along
    # with it, but not the name its children have for it, so they look like orphans.
    class RenamedParents
      class << self
        # Record the new name on those of `roots`. True if there were any, which makes
        # `topology` stale.
        def follow!(topology, roots)
          orphans = topology.orphan_roots.select { roots.include?(it) }
          return false if orphans.empty?

          renames = Git::Renames.load
          followed = false
          orphans.each do |branch|
            old = topology.parent_of(branch)
            now = renames.new_name_of(old)
            next unless parent?(now, branch, topology)

            Output.info "'#{branch}': parent '#{old}' was renamed to '#{now}'"
            Branch.new(branch).set_parent(now)
            followed = true
          end
          followed
        end

        private

        # Whether `name` is the branch that `orphan` is stacked on, and can still be. Its
        # reflog has to know the orphan's base: the old name may have been given to
        # another branch since, which was the parent. A trunk is left to the healing.
        def parent?(name, orphan, topology)
          return false if !topology.branch?(name) || topology.trunk?(name) || Anchors.registered?(name)
          return false if topology.order_branches(orphan).include?(name)

          Git::Branches.was_at?(name, Branch.new(orphan).base)
        end
      end
    end
  end
end
