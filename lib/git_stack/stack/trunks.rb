# frozen_string_literal: true

module GitStack
  module Stack
    # The trunks, in config order, as of when they were loaded. The first is the
    # primary: the fallback when a branch's own trunk cannot be told.
    class Trunks
      attr_reader :names

      class << self
        # Detects and caches one on first use. Configured names are re-checked on every
        # command: a trunk renamed or deleted since would be recorded as a parent, its
        # rebase skipped, and success reported.
        def load
          recorded = configured
          list = live(recorded)
          unless list.empty?
            unregister(configured.reject { list.include?(it) })
            return new(list)
          end

          trunk = detect
          register_only([trunk])
          # A re-detect replaced a configured trunk, so say which one took over.
          Output.info "trunk set to #{trunk}" unless recorded.empty?
          new([trunk])
        end

        def configured = Settings.values_of("stack.trunk")

        def register(names)
          names.each { Settings.add_value("stack.trunk", it) }
          nil
        end

        def unregister(names)
          names.each { Settings.unset_value("stack.trunk", it) }
          nil
        end

        # Make `names` all the trunks there are. The first goes in place of the old ones,
        # as without any the next command would detect one. Not named `replace`: Spinel
        # then types it by `Array#replace`, and it widens to untyped.
        def register_only(names)
          Settings.replace_all("stack.trunk", names.first || "")
          register(names.drop(1))
          nil
        end

        # The remote's default branch, then main/master, or "". Only a local branch
        # counts: `origin/HEAD` naming one this clone lacks is ordinary.
        def detect_or_empty
          name = Git::Remotes.default_branch
          # Resolved, not merely checked: `origin/HEAD` may say `Develop` where git stores
          # `develop` (#108). The empty guard only saves listing every branch twice.
          stored = name.empty? ? "" : Git::Branches.stored_name(name)
          return stored unless stored.empty?

          # Exact, unlike `origin/HEAD` above. That one is the remote's fact; these are our
          # guess, and folding a guess would accept anything that folds to `main` (#101).
          return "main" if Git::Branches.exist?("main")
          return "master" if Git::Branches.exist?("master")

          ""
        end

        # Those of `names`, the configured trunks, that exist. One that was renamed is
        # registered under its new name, so read `configured` again after this.
        #
        # Filled with `<<`: if this widens, `load` hands out two array representations and
        # the binary segfaults.
        def live(names)
          live = []
          names.each do |name|
            now = Git::Branches.exist?(name) ? name : follow!(name)
            live << now unless now.empty?
            Output.info "configured trunk '#{name}' no longer exists; ignoring it" if now.empty?
          end
          live
        end

        # The trunks in words, for a command that lists them. Registers none: merely
        # looking would turn the next `plant my-base` into "main and my-base".
        #
        # Live configured trunks, else detection: `load` and `Commands::Fell` follow the
        # same rule and nothing couples the three, so change them together.
        def summary
          live = Trunks.live(configured)
          return "trunk(s): #{live.join(", ")}" unless live.empty?

          detected = detect_or_empty
          return "trunk(s): #{detected} (auto-detected, not registered)" unless detected.empty?

          "no trunk registered, and none to detect; run '#{PROG} init <branch>' or '#{PROG} plant <branch>'"
        end

        # Rejected rather than deduped: a repeat is a typo (#83). Called after the
        # per-name checks, so `init nope nope` still says "does not exist".
        def check_repeats!(names)
          seen = Set.new
          names.each do |name|
            raise Error, "duplicate trunk '#{name}'" unless seen.add?(name)
          end
          nil
        end

        private

        # Register the trunk that was called `old` under the name it has now, and return
        # that, or "" when it has none.
        #
        # The list comes first, as the branches on the trunk are what it is known by. `sync`
        # moves any that an interruption leaves on the old name.
        def follow!(old)
          now = Git::Renames.load.new_name_of(old)
          children = Branch.parents.select { |_name, parent| parent == old }.keys
          return "" unless moved_to?(now, children)

          Settings.replace_value("stack.trunk", old, now)
          children.each { Branch.new(it).set_parent(now) }
          Output.info "trunk '#{old}' was renamed to '#{now}'"
          now
        end

        # Whether `name`, which a trunk's name leads to, is the one `children` are on. It
        # may be another branch, which had the name before the trunk did.
        def moved_to?(name, children)
          return false if name.empty? || !Git::Branches.exist?(name)
          return false if configured.include?(name) || Anchors.registered?(name)

          children.any? { Git::Branches.was_at?(name, Branch.new(it).base) }
        end

        def detect
          name = detect_or_empty
          raise Error, "cannot determine trunk branch; run '#{PROG} init <branch>'" if name.empty?

          name
        end
      end

      def initialize(names)
        @names = names
      end

      # Not `include?`: Spinel then types it by every `include?` in the program, and it
      # widens to untyped.
      def member?(branch) = @names.include?(branch)

      # The trunk `branch` rests on, from ancestry, for a branch whose parent is
      # unrecorded or deleted. The primary trunk instead would drag stacks built on
      # `develop` over to `main` (#73).
      #
      # The nearest wins, by commits since the branch left it: a branch on `develop`
      # also carries develop's commits over `main`.
      #
      # Once develop is merged into `main`, neither has fewer. The branch rests on the one
      # whose own history is closer: `main` has develop's only through the merge.
      #
      # Raises when only some trunks can be compared with it, as the nearest may be among
      # the others. With none, `branch` itself is gone.
      def containing(branch)
        return @names.first if @names.length < 2

        best = @names.first
        best_count = -1
        unread = ""
        @names.each do |trunk|
          count = Git::Commits.count_beyond(Git::Branches.ref(branch), [Git::Branches.ref(trunk)])
          if count < 0
            unread = trunk
            next
          end

          if best_count < 0 || count < best_count || (count == best_count && closer?(branch, trunk, best))
            best = trunk
            best_count = count
          end
        end
        unless unread.empty? || best_count < 0
          raise Error, "cannot tell which trunk '#{branch}' rests on: git failed to compare it with '#{unread}'"
        end

        best
      end

      private

      def closer?(branch, trunk, other)
        steps = Git::Commits.steps_to_line(Git::Branches.ref(branch), Git::Branches.ref(trunk))
        return false if steps < 0

        others = Git::Commits.steps_to_line(Git::Branches.ref(branch), Git::Branches.ref(other))
        others < 0 || steps < others
      end
    end
  end
end
