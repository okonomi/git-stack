# frozen_string_literal: true

module GitStack
  def self.cmd_create(args)
    name = arg0(args)
    die("usage: #{PROG} create <branch-name> [parent]") if name.empty?
    die("branch '#{name}' already exists") if branch_name_taken?(name)

    # Read only when no parent is named, so that naming one works from a detached HEAD.
    named = args.length > 1 ? args[1] : ""
    below = named.empty? ? current_branch : named
    die("branch '#{below}' does not exist") unless named.empty? || branch_ref_exists?(below)

    # On an anchor the stack rests on the anchor's trunk; elsewhere the new branch
    # joins whatever anchor its parent belongs to.
    on_anchor = configured_anchors.include?(below)
    parent = on_anchor ? containing_trunk(below, trunk_branches) : below
    anchor = on_anchor ? below : get_anchor(below)
    # Only a tracked branch can be in a github stack, so the topology's two scans
    # are skipped for the common `create` on a trunk.
    refuse_github_fork!(StackRepository.load_topology(trunk_branches), below, "") unless on_anchor || get_parent(below).empty?
    mode = git_out("config --get branch.#{sh(below)}.stackSync")

    # A named trunk is read as `restack` reads it, through its upstream. Without a
    # name the branch is cut from HEAD, where the user is standing.
    start = "refs/heads/#{below}"
    if !named.empty? && is_trunk?(below, trunk_branches)
      start = parent_ref(below, trunk_onto_refs(trunk_upstream_rows([below])))
    end
    # `--no-track`: git would make a remote start point the new branch's upstream.
    from = named.empty? ? "" : " --no-track #{sh(start)}"

    # Recorded before the branch exists: a config that cannot be written then stops
    # the command with nothing made, not with a branch that has no parent. The base
    # is the tip the branch is cut from -- the anchor's, which may lag its trunk.
    set_parent(name, parent)
    record_tip_base(name, start)
    err = git_error("checkout -b #{sh(name)}#{from}")
    unless err.empty?
      untrack!(name)
      die("failed to create branch '#{name}'. #{git_says(err)}")
    end
    unless anchor.empty?
      set_anchor(name, anchor)
      mark_anchor_used(anchor) if on_anchor
    end
    set_sync_mode(name, mode) unless mode.empty?
    where = on_anchor ? "#{cyan(parent)} (anchor #{cyan(below)})" : cyan(ref_label(start))
    info "created #{green(name)} on top of #{where}"
  end
end
