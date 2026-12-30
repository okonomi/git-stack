# frozen_string_literal: true

module GitStack
  # Rebase every branch in `root`'s subtree onto its parent, parents first.
  #
  # An untracked branch is left alone, not rebased onto a trunk. With
  # `heal_orphans` (`sync`), a branch whose parent is gone is first reparented onto
  # the trunk its own history rests on -- per branch, since the wrong trunk would
  # drop the commits of the one it was built on.
  #
  # `verb` is passed rather than derived from `heal_orphans`: `drop` heals nothing
  # but must send the user to `restack`. `topology` stays valid for the whole walk,
  # as nothing here creates or deletes refs and a healed orphan roots its own
  # subtree.
  #
  # A branch another worktree holds is rewritten there (`held`, see
  # `other_worktree_checkouts`). When that worktree cannot take it, the branch is
  # skipped with all its descendants -- replaying them onto the stale parent would
  # only have to be undone -- and the skipped names are returned, packed, for the
  # caller to report. The rest of the forest is still restacked.
  #
  # `onto` maps a trunk to the upstream its children restack onto (see
  # `trunk_onto_refs`); it is empty unless `stack.trunkUpstream` is on. `home` is
  # the branch the command was run from, or "".
  def self.restack_subtree(root, trunks, heal_orphans, verb, topology, held, onto, home)
    skipped = ""
    # A Hash for `key?`, not a Set: see `climb_to_root`.
    blocked = {}
    topology.order_branches(root).each do |branch|
      parent = topology.parent_of(branch)

      if heal_orphans && topology.parent_missing?(branch)
        trunk = containing_trunk(branch, trunks)
        info "'#{branch}': parent '#{parent}' no longer exists; reparenting onto trunk '#{trunk}'"
        die("failed to reparent '#{branch}'") unless set_parent(branch, trunk)
        parent = trunk
      end

      # Pre-order, so a parent's verdict is in before its children are reached.
      if blocked.key?(parent)
        info "warning: skipping '#{branch}': its parent '#{parent}' was skipped"
        blocked[branch] = true
        skipped = "#{skipped}#{branch}\n"
        next
      end

      if !parent.empty? && topology.branch?(parent)
        ref = parent_ref(parent, onto)
        behind, ahead = ahead_behind(ref, branch)
        # `behind == 0` has nothing to move but is still re-anchored below, which
        # back-fills a missing base. Nothing moves either, so a busy worktree
        # holding it is no reason to skip.
        if behind > 0
          wt = worktree_of(held, branch)
          busy = wt.empty? ? "" : worktree_busy_reason(wt)
          unless busy.empty?
            info "warning: skipping '#{branch}': its worktree '#{wt}' #{busy}"
            blocked[branch] = true
            skipped = "#{skipped}#{branch}\n"
            next
          end

          if ahead == 0
            # No commits of its own: fast-forward, since `--onto` would re-apply the
            # parent's work and conflict.
            fast_forward!(branch, ref, wt)
          else
            replay_onto!(branch, ref, verb, wt, home)
          end
        end
        # Every path above ends on the parent's tip, skips, or dies.
        record_tip_base(branch, ref)
      end
    end
    skipped
  end

  # Dies, before anything has moved, when this worktree has uncommitted changes and
  # replaying `roots` would rebase a branch in it. git would refuse the rebase
  # anyway, but only once earlier branches had moved. `rebase.autoStash` is no way
  # through: it pops the changes on whichever branch is replayed first.
  #
  # A branch another worktree holds is replayed there and has its own check (see
  # `worktree_busy_reason`). `new_parent` is the parent `drop` is about to give the
  # roots, or "".
  def self.refuse_uncommitted!(roots, trunks, topology, held, onto, verb, new_parent)
    # Submodules are ignored, as `git rebase` ignores them.
    return nil if git_out("--no-optional-locks status --porcelain --untracked-files=no --ignore-submodules").empty?

    roots.each do |root|
      # A Hash for `key?`, not a Set: see `climb_to_root`.
      moving = {}
      topology.order_branches(root).each do |branch|
        parent = topology.parent_of(branch)
        parent = new_parent if branch == root && !new_parent.empty?
        parent = containing_trunk(branch, trunks) if verb == "sync" && topology.parent_missing?(branch)
        next if parent.empty? || !topology.branch?(parent)
        next unless moving.key?(parent) || ahead_behind(parent_ref(parent, onto), branch)[0] > 0

        moving[branch] = true
        next unless worktree_of(held, branch).empty?

        die("this worktree has uncommitted changes, and '#{verb}' would rebase '#{branch}' in it.\n" \
            "Commit or stash them, then re-run '#{PROG} #{verb}'. No branch has been rebased.")
      end
    end
    nil
  end

  # Dies listing the branches `restack_subtree` skipped, if any, in place of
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
    refuse_uncommitted!(replayed, trunks, topology, held, onto, verb, "")

    skipped = ""
    roots.each do |stack|
      info "#{gerund} stack rooted at #{cyan(stack)}"
      # `restack` still replays a github stack: asked for by name, it is the user's
      # call, and `submit` then pushes the result.
      if heal_orphans && sync_mode_of(stack) == "github"
        skipped = "#{skipped}#{github_take_in!(stack, trunks, topology, original, held, onto, fetched)}"
        next
      end
      skipped = "#{skipped}#{restack_subtree(stack, trunks, heal_orphans, verb, topology, held, onto, original)}"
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
