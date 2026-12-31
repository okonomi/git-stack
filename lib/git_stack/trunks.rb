# frozen_string_literal: true

module GitStack
  # The trunks, in config order, as of when they were loaded. `plant` and `fell`
  # edit the configured list, dead names included, so they use `configured_trunks`.
  #
  # Trunks are peers. The first configured one is the primary: the fallback when a
  # branch's own trunk cannot be told (see `containing`).
  class Trunks
    # Every trunk, auto-detecting and caching one on first use.
    #
    # Configured names are re-checked here, for every command, because a trunk
    # renamed or deleted after `init` leaves a ghost: `sync` and `drop` would record
    # it as a parent, skip the rebase, and report success. Survivors are re-cached so
    # the notice prints once, and an empty list re-detects as an unset key does.
    def self.load
      configured = GitStack.configured_trunks
      list = GitStack.live_trunks(configured)
      unless list.empty?
        GitStack.set_trunks(list) if list.length != configured.length
        return new(list)
      end

      trunk = GitStack.detect_trunk
      GitStack.set_trunks([trunk])
      # A re-detect replaced a configured trunk, so say which one took over.
      GitStack.info "trunk set to #{trunk}" unless configured.empty?
      new([trunk])
    end

    def initialize(names)
      @names = names
      nil
    end

    def names
      @names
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
        out = GitStack.git_out("rev-list --count #{GitStack.branch_ref(trunk)}..#{GitStack.branch_ref(branch)}")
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
  def self.configured_trunks
    out = git_out("config --get-all stack.trunk")
    out.split("\n").map { |line| line.strip }.reject { |name| name.empty? }.uniq
  end

  # Replace the trunk list with exactly `trunks`.
  def self.set_trunks(trunks)
    # Fails when the key is absent, which is fine.
    git_config_write("--unset-all stack.trunk")
    trunks.each do |trunk|
      git_config_write("--add stack.trunk #{sh(trunk)}")
    end
  end

  # The trunk to auto-detect -- the remote's default branch, then main/master -- or
  # "" when none fits. Split from `detect_trunk` because `plant`/`fell` report the
  # answer without dying on its absence.
  #
  # Every candidate must be a local branch. `origin/HEAD` naming a branch this clone
  # lacks is ordinary, and storing it would leave a phantom trunk.
  #
  # Strips `refs/remotes/origin/` itself rather than asking for `--short`, which
  # answers `remotes/origin/<name>` when a local branch is named `origin/<name>`.
  def self.detect_trunk_or_empty
    name = git_out("symbolic-ref --quiet refs/remotes/origin/HEAD").delete_prefix("refs/remotes/origin/")
    # Resolved, not merely checked: `origin/HEAD` may say `Develop` where git stores
    # `develop` (#108). The empty guard only saves listing every branch twice.
    stored = name.empty? ? "" : stored_refname(name)
    return stored unless stored.empty?

    # Exact, unlike `origin/HEAD` above. That one is the remote's fact; these are our
    # guess, and folding a guess would accept anything that folds to `main` (#101).
    return "main" if branch_ref_exists?("main")
    return "master" if branch_ref_exists?("master")

    ""
  end

  def self.detect_trunk
    name = detect_trunk_or_empty
    die("cannot determine trunk branch; run '#{PROG} init <branch>'") if name.empty?

    name
  end

  # The configured trunks that still exist, announcing each that doesn't. A `git`
  # call per trunk rather than an `existing_branches` scan: there is rarely more
  # than one.
  #
  # `select` on a concrete receiver (see `configured_trunks`). If this widens,
  # `Trunks.load` hands out two array representations and the cast segfaults.
  def self.live_trunks(configured)
    configured.select do |trunk|
      live = branch_ref_exists?(trunk)
      info "configured trunk '#{trunk}' no longer exists; ignoring it" unless live
      live
    end
  end

  # `plant`/`fell` with no arguments: report the trunks without registering one.
  #
  # Not `init`'s listing, which registers what it detects: merely looking would turn
  # the next `plant my-base` into "main and my-base", and it dies in a repo `fell`
  # has to work in. A detection is labelled as one because `fell` cannot remove it.
  #
  # The order -- live configured trunks, else detection -- restates
  # `Trunks.load`'s rule, as `Commands::Fell` does. Nothing couples the three, so
  # change them together.
  def self.report_trunks
    live = live_trunks(configured_trunks)
    unless live.empty?
      info "trunk(s): #{live.join(", ")}"
      return nil
    end

    detected = detect_trunk_or_empty
    if detected.empty?
      info "no trunk registered, and none to detect; run '#{PROG} init <branch>' or '#{PROG} plant <branch>'"
    else
      info "trunk(s): #{detected} (auto-detected, not registered)"
    end
    nil
  end

  # Rejected rather than deduped: a repeat is a typo, and a stored one drew a trunk's
  # subtree twice (#83). Called after the per-name checks, so `init nope nope` still
  # says "does not exist".
  def self.check_trunk_repeats!(names)
    seen = Set.new
    names.each do |name|
      die("duplicate trunk '#{name}'") if seen.include?(name)

      seen.add(name)
    end
    nil
  end

  # With `stack.trunkUpstream`, a branch whose parent is a trunk is restacked onto
  # and measured against the trunk's upstream (`origin/main`), which `git fetch`
  # updates from any worktree -- unlike the local trunk, which is usually checked
  # out in another one and refuses both `pull` and `fetch origin main:main` there.
  # Off by default: it moves the base off a `main` the user just pulled, drops
  # unpushed trunk commits from it, and has `sync` touch the network.
  #
  # `stackParent` still names the trunk branch. The upstream is resolved per run,
  # per trunk, so a trunk without one keeps its local ref.

  # `stack.trunkUpstream` as a boolean. A value git cannot read as one dies rather
  # than reading as false, which would silently restack onto the stale local trunk.
  #
  # Unset, it follows `stack.defaultSync`: a github stack is merged into the trunk
  # as GitHub sees it, and the stale local trunk would count GitHub's own merges
  # as the stack's commits. `mode github` writes it outright (see `Commands::Mode`).
  def self.trunk_upstream_enabled?
    raw = git_out("config --get stack.trunkUpstream")
    return git_out("config --get stack.defaultSync") == "github" if raw.empty?

    value = git_out("config --type=bool --get stack.trunkUpstream")
    die("stack.trunkUpstream must be true or false, not '#{raw}'") if value.empty?
    value == "true"
  end

  # The rows of `upstream_rows`, or none unless `stack.trunkUpstream` is on.
  def self.trunk_upstream_rows(trunks)
    trunk_upstream_enabled? ? upstream_rows(trunks) : []
  end

  # "<trunk>\t<upstream ref>\t<remote>" for every trunk with an upstream.
  #
  # `for-each-ref`'s `%(upstream)`, not `<trunk>@{upstream}`: that is a rev, so a
  # tag named after the trunk makes it ambiguous (#96), and `refs/heads/main@{u}`
  # is not accepted either.
  def self.upstream_rows(trunks)
    refs = trunks.map { |trunk| " #{branch_ref(trunk)}" }.join("")
    out = git_out("for-each-ref --format='%(refname)%09%(upstream)%09%(upstream:remotename)'#{refs}")
    # The pattern also matches a level down (`main` finds `main/x`), hence the
    # exact-name test.
    unpack_lines(out).map { |row| row.delete_prefix("refs/heads/") }.select do |row|
      trunks.include?(tab_field(row, 0)) && !tab_field(row, 1).empty?
    end
  end

  # Field `index` of a tab-separated row, or "" past its end. One field at a time,
  # not `split` mapped over the rows: an array of arrays widens under Spinel.
  def self.tab_field(row, index)
    fields = row.split("\t")
    index < fields.length ? fields[index] : ""
  end

  # `sync`'s fetch, of each remote a trunk's upstream lives on. A failed fetch
  # only warns: offline, the last fetched upstream is still a better base than
  # giving up. Remote "." is this repository, with nothing to fetch.
  #
  # Returns the run's fetch record for `fetch_once`, built here rather than passed
  # in as `{}`: an empty literal handed between methods widens to untyped under
  # Spinel.
  def self.fetch_trunk_remotes(rows)
    fetched = {}
    remotes = rows.map { |row| tab_field(row, 2) }
    remotes.reject { |remote| remote.empty? || remote == "." }.uniq.each do |remote|
      info "fetching #{cyan(remote)}"
      err = git_error("fetch --quiet #{sh(remote)}")
      fetched[remote] = err.empty? ? "ok" : "failed"
      info "warning: fetching '#{remote}' failed; using what was fetched last. #{git_says(err)}" unless err.empty?
    end
    fetched
  end

  # Fetch `remote` unless this run already did, and say whether that worked.
  # `fetched` is the run's remote -> "ok"/"failed" record: `sync` fetches for the
  # trunks' upstreams and again for each github stack, often the same remote, and
  # a second fetch only repeats the network round trip -- or, offline, the wait.
  def self.fetch_once(remote, fetched)
    unless fetched.key?(remote)
      info "fetching #{cyan(remote)}"
      fetched[remote] = git_ok("fetch --quiet #{sh(remote)}") ? "ok" : "failed"
    end
    fetched[remote] == "ok"
  end

  # A full ref as the user would type it: `main`, `origin/main`.
  def self.ref_label(ref)
    return ref.delete_prefix("refs/heads/") if ref.start_with?("refs/heads/")

    ref.delete_prefix("refs/remotes/")
  end
end
