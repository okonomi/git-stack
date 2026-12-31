# frozen_string_literal: true

module GitStack
  # Readers for `"<left>\t<right>"` lines. A line with no tab answers "", which
  # every caller skips, so malformed and trailing empty lines need no guard of their
  # own.
  def self.tab_head(line)
    tab = line.index("\t")
    return "" if tab.nil?

    line[0...tab]
  end

  def self.tab_tail(line)
    tab = line.index("\t")
    return "" if tab.nil?

    line[(tab + 1)..-1]
  end

  # A list packed one entry per line, wherever it has to be a hash value: Spinel
  # widens an array-valued hash to `Hash[String, untyped]`. A plain `Array[String]`
  # ivar infers fine and needs no packing.
  #
  # `unpack_lines`' `split` re-introduces the concrete element type that `map`,
  # `reject`, `sort` and `each_slice` downstream need. `pack_lines([])` is "", not
  # "\n", so a round trip is a no-op.
  def self.pack_lines(lines)
    lines.map { |line| "#{line}\n" }.join("")
  end

  def self.unpack_lines(packed)
    packed.split("\n").reject { |line| line.empty? }
  end

  # Branches per batched `for-each-ref`. Not smaller: each batch is a git process
  # whose fixed cost grows with the repository. Not unbounded: every row carries a
  # column for each parent in the batch, so the readback parses CHUNK^2 fields.
  AHEAD_BEHIND_CHUNK = 128

  # The distinct parent refs in `group`, packed, one per `%(ahead-behind:)` column.
  # `uniq` keeps first-occurrence order, which `ahead_behind_columns` reads back as
  # column numbers.
  def self.ahead_behind_bases(group)
    pack_lines(unpack_lines(group).map { |pl| tab_tail(pl) }.reject { |parent| parent.empty? }.uniq)
  end

  # `group`'s branches as the batch's ref arguments.
  def self.ahead_behind_refs(group)
    branches = unpack_lines(group).map { |pl| tab_head(pl) }.reject { |branch| branch.empty? }
    branches.map { |branch| " #{branch_ref(branch)}" }.join("")
  end

  # branch -> the for-each-ref column holding its counts, built once per batch.
  #
  # `bases` is split raw, not through `unpack_lines`: its only producer already
  # drops empties, and `ahead_behind_chunk` has to split it identically.
  def self.ahead_behind_columns(group, bases)
    parent_col = {}
    bases.split("\n").each_with_index do |b, col|
      parent_col[b] = col
    end

    cols = {}
    unpack_lines(group).each do |pl|
      branch = tab_head(pl)
      next if branch.empty?

      col = parent_col[tab_tail(pl)]
      cols[branch] = col unless col.nil?
    end
    cols
  end

  # One batch's output as "<branch>\t<behind>\t<ahead>" lines. Each row is
  # "<refname>\t<col0>\t<col1>..."; `cols` says which column is the branch's own.
  def self.ahead_behind_readback(output, cols)
    result = ""
    output.split("\n").each do |row|
      branch = tab_head(row).delete_prefix("refs/heads/")
      next if branch.empty?

      idx = cols[branch]
      next if idx.nil?

      col = tab_tail(row).split("\t")[idx]
      next if col.nil? || col.empty?

      # The atom prints "<ahead> <behind>"; callers want [behind, ahead].
      ab = col.split(" ")
      next if ab.length != 2

      result = "#{result}#{branch}\t#{ab[1].to_i}\t#{ab[0].to_i}\n"
    end
    result
  end

  # One batch of scan_ahead_behind: a `for-each-ref` over up to AHEAD_BEHIND_CHUNK
  # branches, one `%(ahead-behind:)` atom per distinct parent. Empty on git < 2.41,
  # where the atom fails and `tree` falls back per node.
  def self.ahead_behind_chunk(group)
    refs = ahead_behind_refs(group)
    return "" if refs.empty?

    bases = ahead_behind_bases(group)
    # Each base is already a full ref (see `TrunkRefs#ref_of`), left unquoted: the
    # atom sits inside `fmt`, which is `sh`-quoted whole, so inner quotes would nest
    # and break it.
    atoms = bases.split("\n").map { |b| "\t%(ahead-behind:#{b})" }
    fmt = "%(refname)#{atoms.join("")}"

    out = git_out("for-each-ref --format=#{sh(fmt)}#{refs}")
    ahead_behind_readback(out, ahead_behind_columns(group, bases))
  end

  # name -> "<behind>\t<ahead>", parsed once so each node's lookup is O(1). Packed
  # rather than Array[Integer] values, which Spinel widens (see pack_lines).
  def self.ahead_behind_index(ab)
    index = {}
    unpack_lines(ab).each do |line|
      fields = line.split("\t")
      next if fields.length != 3

      index[fields[0]] = "#{fields[1]}\t#{fields[2]}"
    end
    index
  end
end
