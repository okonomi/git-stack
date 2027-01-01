# frozen_string_literal: true

module GitStack
  # Reads what git and gh print: one entry per line, fields split by tabs. A few Hash
  # values are kept in the same form, where Spinel would widen an Array.
  class Rows
    class << self
      # `head` and `tail` read `"<left>\t<right>"` lines. One with no tab answers "",
      # which callers skip.
      def head(line)
        tab = line.index("\t")
        return "" if tab.nil?

        line[0...tab]
      end

      def tail(line)
        tab = line.index("\t")
        return "" if tab.nil?

        line[(tab + 1)..]
      end

      def unpack(text) = text.split("\n").reject(&:empty?)

      # Field `index` of a tab-separated row, or "" past its end. Not `split` mapped
      # over the rows: an array of arrays widens under Spinel.
      def field(row, index) = row.split("\t")[index] || ""
    end
  end
end
