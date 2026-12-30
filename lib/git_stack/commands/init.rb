# frozen_string_literal: true

module GitStack
  # `plant`/`fell` with no arguments: report the trunks without registering one.
  #
  # Not `init`'s listing, which registers what it detects: merely looking would turn
  # the next `plant my-base` into "main and my-base", and it dies in a repo `fell`
  # has to work in. A detection is labelled as one because `fell` cannot remove it.
  #
  # The order -- live configured trunks, else detection -- restates
  # `trunk_branches`' rule, as `cmd_fell` does. Nothing couples the three, so change
  # them together.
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

  # Set the whole trunk list; `plant`/`fell` edit it one name at a time.
  def self.cmd_init(args)
    if args.empty?
      # Unlike `report_trunks`, registers a detection: recording the trunk is
      # `init`'s job.
      trunks = trunk_branches
      info "trunk(s): #{trunks.join(", ")}"
      return
    end

    # Exact stored names (see `branch_ref_exists?`): a loose match let
    # `init main Main` store one branch as two trunks. Not deduped by commit
    # either, since `containing_trunk` supports trunks at the same commit.
    refs = existing_branches
    args.each do |trunk|
      die("branch '#{trunk}' does not exist") unless refs.include?(trunk)
    end
    check_trunk_repeats!(args)

    set_trunks(args)
    info "trunk set to #{args.join(", ")}"
  end
end
