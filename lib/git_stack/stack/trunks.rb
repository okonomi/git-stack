# frozen_string_literal: true

module GitStack
  module Stack
    # The trunks, in config order, as of when they were loaded. `plant` and `fell`
    # edit the configured list, dead names included, so they use `configured`.
    #
    # Trunks are peers. The first configured one is the primary: the fallback when a
    # branch's own trunk cannot be told (see `containing`).
    class Trunks
      attr_reader :names

      # Every trunk, auto-detecting and caching one on first use.
      #
      # Configured names are re-checked here, for every command, because a trunk
      # renamed or deleted after `init` leaves a ghost: `sync` and `drop` would record
      # it as a parent, skip the rebase, and report success. Survivors are re-cached so
      # the notice prints once, and an empty list re-detects as an unset key does.
      def self.load
        configured = Trunks.configured
        list = live(configured)
        unless list.empty?
          save(list) if list.length != configured.length
          return new(list)
        end

        trunk = detect
        save([trunk])
        # A re-detect replaced a configured trunk, so say which one took over.
        Output.info "trunk set to #{trunk}" unless configured.empty?
        new([trunk])
      end

      # Every configured trunk, in config order.
      #
      # `map`/`reject` rather than an `each`/`<<` accumulator, here and wherever
      # git-stack filters a `split`: a fresh `[]` fed from a block widens to
      # `Array[untyped]`. Spinel resolves these array methods only on a concrete
      # receiver, so a chain must start at something typed (a `split`, `keys`, or a
      # pinned parameter).
      #
      # `uniq` because validating input cannot fix a list already doubled by an old
      # `init main main` or a hand-written `config --add` (#83).
      def self.configured
        out = Git.out("config --get-all stack.trunk")
        out.split("\n").map { |line| line.strip }.reject { |name| name.empty? }.uniq
      end

      # Replace the trunk list with exactly `trunks`.
      def self.save(trunks)
        # Fails when the key is absent, which is fine.
        Git::Config.unset_all("stack.trunk")
        trunks.each do |trunk|
          Git::Config.add_value("stack.trunk", trunk)
        end
      end

      # The trunk to auto-detect -- the remote's default branch, then main/master -- or
      # "" when none fits. Split from `detect` because `plant`/`fell` report the
      # answer without dying on its absence.
      #
      # Every candidate must be a local branch. `origin/HEAD` naming a branch this clone
      # lacks is ordinary, and storing it would leave a phantom trunk.
      #
      # Strips `refs/remotes/origin/` itself rather than asking for `--short`, which
      # answers `remotes/origin/<name>` when a local branch is named `origin/<name>`.
      def self.detect_or_empty
        name = Git.out("symbolic-ref --quiet refs/remotes/origin/HEAD").delete_prefix("refs/remotes/origin/")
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

      def self.detect
        name = detect_or_empty
        Output.die("cannot determine trunk branch; run '#{PROG} init <branch>'") if name.empty?

        name
      end

      # The configured trunks that still exist, announcing each that doesn't. A `git`
      # call per trunk rather than a `Git::Branches.all` scan: there is rarely more
      # than one.
      #
      # `select` on a concrete receiver (see `configured`). If this widens,
      # `load` hands out two array representations and the cast segfaults.
      def self.live(configured)
        configured.select do |trunk|
          live = Git::Branches.exist?(trunk)
          Output.info "configured trunk '#{trunk}' no longer exists; ignoring it" unless live
          live
        end
      end

      # `plant`/`fell` with no arguments: report the trunks without registering one.
      #
      # Not `init`'s listing, which registers what it detects: merely looking would turn
      # the next `plant my-base` into "main and my-base", and it dies in a repo `fell`
      # has to work in. A detection is labelled as one because `fell` cannot remove it.
      #
      # The order -- live configured trunks, else detection -- restates `load`'s rule, as
      # `Commands::Fell` does. Nothing couples the three, so change them together.
      def self.report
        live = Trunks.live(configured)
        unless live.empty?
          Output.info "trunk(s): #{live.join(", ")}"
          return nil
        end

        detected = detect_or_empty
        if detected.empty?
          Output.info "no trunk registered, and none to detect; run '#{PROG} init <branch>' or '#{PROG} plant <branch>'"
        else
          Output.info "trunk(s): #{detected} (auto-detected, not registered)"
        end
        nil
      end

      # Rejected rather than deduped: a repeat is a typo, and a stored one drew a trunk's
      # subtree twice (#83). Called after the per-name checks, so `init nope nope` still
      # says "does not exist".
      def self.check_repeats!(names)
        seen = Set.new
        names.each do |name|
          Output.die("duplicate trunk '#{name}'") if seen.include?(name)

          seen.add(name)
        end
        nil
      end

      def initialize(names)
        @names = names
        nil
      end

      # Not `include?`: Spinel then types it by every `include?` in the program, and it
      # widens to untyped.
      def member?(branch)
        @names.include?(branch)
      end

      # The trunk `branch` rests on, from ancestry rather than config -- for a branch
      # whose parent is unrecorded or deleted. Naming the primary trunk instead dragged
      # stacks built on `develop` over to `main` (#73).
      #
      # The nearest trunk wins: `<trunk>..<branch>` counts the commits since the branch
      # left it, and a branch on `develop` also carries develop's commits over `main`.
      # Ties keep config order, so the primary trunk breaks them.
      def containing(branch)
        return @names[0] if @names.length < 2

        best = @names[0]
        best_count = -1
        @names.each do |trunk|
          out = Git.out("rev-list --count #{Git::Branches.ref(trunk)}..#{Git::Branches.ref(branch)}")
          # Empty when the range failed to resolve; skipped, or `"".to_i`'s 0 would win.
          next if out.empty?

          count = out.to_i
          if best_count < 0 || count < best_count
            best = trunk
            best_count = count
          end
        end
        best
      end
    end
  end
end
