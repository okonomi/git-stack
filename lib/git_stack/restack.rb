# frozen_string_literal: true

module GitStack
  # Dies listing the branches `StackRestacker#restack` skipped, if any, in place of
  # `done.`: a partial restack must not read as success to a script.
  def self.report_skipped!(skipped, verb)
    names = unpack_lines(skipped)
    return nil if names.empty?

    die("#{verb} skipped #{names.length} branch(es): #{names.join(", ")}\n" \
        "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'.")
    nil
  end

  # The shared body of `restack` and `sync`, returning to the starting branch.
  #
  # `restack` replays only the current stack; anything more would rebase branches
  # the user never named. `sync` also takes every orphaned stack, because `tree`
  # prints "run sync" beside an orphan wherever it is run (#55). An untracked but
  # live parent is not broken, so it never widens the scope.
  #
  # Run from an anchor or a stack on one, `sync` takes that anchor's stacks and
  # only its own orphans, then moves the anchor up to its trunk. The orphans of
  # other worktrees are left to them, unless `all`: their stacks may be mid-edit
  # there, and healing them rebases branches this worktree never touched.
  def self.run_stack_rebase(heal_orphans, verb, gerund, all, prune)
    original = current_branch
    trunks = trunk_branches
    # Planned from one pre-heal snapshot; the heal rewrites config only.
    topology = StackRepository.load_topology(trunks)
    anchor = heal_orphans ? scope_anchor(original, live_anchors) : ""
    outside = 0
    if anchor.empty?
      root = topology.stack_root(original)
      roots = heal_orphans ? topology.rebase_roots(root) : [root]
    else
      # Assigned here, not beside `anchor` with a `{}` fallback: that literal widens
      # `anchor_stacks` to untyped under Spinel.
      members = anchor_memberships
      orphans = topology.orphan_roots
      mine = orphans.select { |name| all || members[name] == anchor }
      outside = orphans.length - mine.length
      roots = topology.with_roots(anchor_stacks(topology, members, anchor, trunks), mine)
    end
    held = other_worktree_checkouts(original)
    # Only `sync` fetches: `restack` has never touched the network.
    upstreams = trunk_upstream_rows(trunks)
    # remote -> "ok"/"failed", shared by every fetch below (see `fetch_once`).
    fetched = fetch_trunk_remotes(upstreams, heal_orphans)
    onto = trunk_onto_refs(upstreams)

    # A github stack is moved to its remote's tips, with a check of its own, and
    # learns from GitHub what has merged.
    replayed = roots.reject { |stack| heal_orphans && sync_mode_of(stack) == "github" }
    if heal_orphans
      homes = drop_merged!(replayed, trunks, topology, onto)
      unless homes.empty?
        prune_merged!(homes, prune, held)
        original = current_branch
        before = topology
        topology = StackRepository.load_topology(trunks)
        github = roots.reject { |stack| replayed.include?(stack) }
        replayed = surviving_roots(replayed, before, topology, homes)
        roots = replayed + github
      end
      note_finished(replayed, trunks, topology, onto)
    end
    # Only now: dropping merged branches may have replaced `topology` and `original`.
    restacker = StackRestacker.new(trunks, topology, held, onto, original, heal_orphans, verb)
    restacker.refuse_uncommitted!(replayed, "")

    skipped = ""
    roots.each do |stack|
      info "#{gerund} stack rooted at #{cyan(stack)}"
      # `restack` still replays a github stack: asked for by name, it is the user's
      # call, and `submit` then pushes the result.
      if heal_orphans && sync_mode_of(stack) == "github"
        skipped = "#{skipped}#{github_take_in!(stack, trunks, topology, original, held, onto, fetched)}"
        next
      end
      skipped = "#{skipped}#{restacker.restack(stack)}"
    end

    err = git_error("checkout #{sh(original)}")
    unless err.empty?
      die("#{verb} completed, but returning to '#{original}' failed;\n" \
          "you are now on '#{current_branch_or_empty}'. Check out '#{original}' manually. #{git_says(err)}")
    end
    unless anchor.empty?
      follow_anchor(anchor, parent_ref(containing_trunk(anchor, trunks), onto), original, held)
      if outside > 0
        info "note: left #{outside} orphaned stack(s) outside anchor '#{anchor}' alone; run '#{PROG} sync --all' to heal them too"
      end
    end
    report_skipped!(skipped, verb)
    info green("done.")
    nil
  end

  # The anchor whose scope `sync` runs in from `branch`: the anchor itself, or the
  # one `branch`'s stack records. "" outside any. `anchors` is `live_anchors`, so
  # a stack still naming an unregistered anchor is not scoped by it.
  def self.scope_anchor(branch, anchors)
    return branch if anchors.include?(branch)

    anchor = get_anchor(branch)
    anchors.include?(anchor) ? anchor : ""
  end

  # Fast-forward `anchor` to `ref`, the trunk ref its stacks were restacked onto,
  # so a stack created on it next starts from there.
  #
  # Only ever a fast-forward, and a warning rather than a failure when that is not
  # possible: the anchor is not a stack branch, so nothing of the user's is
  # replayed onto it, and commits on it are theirs to keep.
  #
  # Checked out -- here (`here` is the current branch) or in another worktree --
  # it is merged there, since git refuses to move a branch under a worktree.
  # Otherwise `update-ref` with the old value, which fails rather than clobbers a
  # concurrent move.
  def self.follow_anchor(anchor, ref, here, held)
    behind, ahead = ahead_behind(ref, anchor)
    return nil if behind == 0

    target = ref_label(ref)
    if ahead > 0
      info "warning: leaving anchor '#{anchor}' where it is: it has #{ahead} commit(s) of its own, so it cannot fast-forward to '#{target}'"
      return nil
    end

    wt = anchor == here ? git_out("rev-parse --show-toplevel") : worktree_of(held, anchor)
    if wt.empty?
      info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}"
      old = git_out("rev-parse #{branch_ref(anchor)}")
      err = git_error("update-ref #{sh("refs/heads/#{anchor}")} #{sh(git_out("rev-parse #{sh(ref)}"))} #{sh(old)}")
    else
      busy = worktree_busy_reason(wt)
      unless busy.empty?
        info "warning: leaving anchor '#{anchor}' where it is: its worktree '#{wt}' #{busy}"
        return nil
      end
      shown = anchor == here ? "" : worktree_suffix(wt)
      info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}#{shown}"
      err = git_error("#{worktree_at(wt)}merge --ff-only --quiet #{sh(ref)}")
    end
    info "warning: failed to fast-forward anchor '#{anchor}' to '#{target}'. #{git_says(err)}" unless err.empty?
    nil
  end
end
