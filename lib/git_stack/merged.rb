# frozen_string_literal: true

module GitStack
  # Where `branch`'s own commits begin, or "" when it has none.
  #
  # Counted from the recorded base. Without that, a branch just created on a parent
  # that then lands would be dropped before its first commit.
  def self.own_base(branch, ref)
    tip = Branches.ref(branch)
    base = get_base(branch)
    base = Git.out("merge-base #{tip} #{Git.sh(ref)}") if base.empty? || !Git.ok?("merge-base --is-ancestor #{Git.sh(base)} #{tip}")
    return "" if base.empty? || Git.out("rev-list --count #{Git.sh(base)}..#{tip}") == "0"

    base
  end

  # How much of `branch` its trunk, `ref`, already has, by a merge commit, a rebase
  # merge or a squash merge: "all" up to its tip, its "own" commits, or "" when
  # neither, or when it has none. Asked of git alone, so it needs no host and no `gh`.
  def self.landed_part(branch, ref)
    behind, ahead = ahead_behind(ref, branch)
    return "" if behind == 0

    base = own_base(branch, ref)
    return "" if base.empty?

    tip = Branches.ref(branch)
    if ahead == 0
      # A standby branch moved up to its trunk by hand looks the same, its base being
      # older. A merge commit leaves the branch off the trunk's own line; moving up
      # puts it on that line.
      line = Rows.unpack(Git.out("rev-list --first-parent #{Git.sh(base)}..#{Git.sh(ref)}"))
      return line.include?(Git.out("rev-parse #{tip}")) ? "" : "all"
    end
    # Commits that cancel out, or change nothing, would pass both tests below.
    return "" if Git.ok?("diff --quiet #{Git.sh(base)} #{tip}")

    # Squash merge: merging the branch again would change nothing. Lost once the
    # trunk edits the same lines, which is what the patch-ids below survive.
    merged = Rows.unpack(Git.out("merge-tree --write-tree #{Git.sh(ref)} #{tip}"))
    return "all" if !merged.empty? && merged[0] == Git.out("rev-parse #{Git.sh("#{ref}^{tree}")}")

    # `git cherry` passes over merge commits, so it cannot vouch for a range with one.
    return "" unless Git.out("rev-list --merges --count #{Git.sh(base)}..#{tip}") == "0"

    own = Rows.unpack(Git.out("cherry #{Git.sh(ref)} #{tip} #{Git.sh(base)}"))
    !own.empty? && own.all? { |line| line.start_with?("- ") } ? "own" : ""
  end

  # Give `child` a new parent because its old one, `merged`, has landed. The base
  # stays: it marks where the child's own commits begin, and moving it to the
  # merge-base would replay the landed ones.
  def self.reparent_past!(child, merged, parent)
    Output.die("failed to reparent '#{child}' onto '#{parent}'") unless set_parent(child, parent)
    record_tip_base(child, "refs/heads/#{merged}") if get_base(child).empty?
    nil
  end
end
