# frozen_string_literal: true

module GitStack
  # Lists and records carried in a String -- one entry per line, fields split by tabs
  # -- as git prints them, and because Spinel widens the nested collections that would
  # otherwise hold them.
  class Rows
    # `head` and `tail` read `"<left>\t<right>"` lines. A line with no tab answers "",
    # which every caller skips, so malformed and trailing empty lines need no guard of
    # their own.
    def self.head(line)
      tab = line.index("\t")
      return "" if tab.nil?

      line[0...tab]
    end

    def self.tail(line)
      tab = line.index("\t")
      return "" if tab.nil?

      line[(tab + 1)..-1]
    end

    # A list packed one entry per line, wherever it has to be a hash value: Spinel
    # widens an array-valued hash to `Hash[String, untyped]`. A plain `Array[String]`
    # ivar infers fine and needs no packing.
    #
    # The `split` in `unpack` re-introduces the concrete element type that `map`,
    # `reject`, `sort` and `each_slice` downstream need. `pack([])` is "", not "\n", so
    # a round trip is a no-op.
    def self.pack(lines)
      lines.map { |line| "#{line}\n" }.join("")
    end

    def self.unpack(packed)
      packed.split("\n").reject { |line| line.empty? }
    end

    # Field `index` of a tab-separated row, or "" past its end. One field at a time,
    # not `split` mapped over the rows: an array of arrays widens under Spinel.
    def self.field(row, index)
      fields = row.split("\t")
      index < fields.length ? fields[index] : ""
    end
  end
end
