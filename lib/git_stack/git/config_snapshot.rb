# frozen_string_literal: true

module GitStack
  class Git
    # The settings whose keys match a pattern, as of when they were loaded: one git
    # process for them all, where asking for a key costs one each.
    class ConfigSnapshot
      class << self
        # `pattern` is matched against keys as git prints them (see `stored_key`).
        def load(pattern) = new(Git.records!("config --show-scope --null --get-regexp #{Git.sh(pattern)}"))
      end

      # `records` alternate: the scope a setting is from, then "<key>\n<value>", or
      # "<key>" alone for one written without `=`.
      def initialize(records)
        @last = {}
        # key -> "<value>\0<value>\0...", packed because Spinel widens Array values.
        @all = {}
        # `@last` for the repository's own config file alone.
        @local = {}
        scope = ""
        records.each_with_index do |record, i|
          if i.even?
            scope = record
            next
          end
          key, value = record.split("\n", 2)
          value = value.nil? ? "" : value.strip
          @last[key] = value
          @all[key] = "#{@all[key]}#{value}\0"
          @local[key] = value if scope == "local"
        end
      end

      # The value git would use for `key`, or "".
      def read_value(key) = @last[stored_key(key)] || ""

      # Whether the repository's own config gives `key` this value, "" being none. The
      # same value from the user's config is no reason not to write it here.
      def local?(key, value) = (@local[stored_key(key)] || "") == value

      # Every value of `key`. `uniq` because a hand-written `config --add` can list one
      # twice (#83).
      def read_values(key) = @all[stored_key(key)].to_s.split("\0").reject(&:empty?).uniq

      # "true", "false", or "" when `key` is unset or no boolean. Only git knows every
      # spelling, such as `on` or a key without a value, so it is asked about those.
      def read_boolean(key)
        return "" unless @last.key?(stored_key(key))

        value = read_value(key)
        return value if %w[true false].include?(value)

        Git.out("config --type=bool --get #{Git.sh(key)}")
      end

      # branch -> value, for each `branch.<name>.<variable>` that is not blank.
      def read_by_branch(variable)
        suffix = ".#{variable.downcase}"
        values = {}
        @last.each do |key, value|
          next if value.empty? || !key.start_with?("branch.") || !key.end_with?(suffix)

          values[key.delete_prefix("branch.").delete_suffix(suffix)] = value
        end
        values
      end

      private

      # git prints the section and the variable in lower case; only what is between
      # them, such as a branch name, keeps its case.
      def stored_key(key)
        first = key.index(".").to_i
        last = key.rindex(".").to_i
        "#{key[0...first].downcase}#{key[first...last]}#{key[last..].downcase}"
      end
    end
  end
end
