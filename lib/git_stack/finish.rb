# frozen_string_literal: true

module GitStack
  # Dies listing the branches `Restacker#restack` skipped, if any, in place of
  # `done.`: a partial restack must not read as success to a script.
  def self.report_skipped!(skipped, verb)
    names = Rows.unpack(skipped)
    return nil if names.empty?

    Output.die("#{verb} skipped #{names.length} branch(es): #{names.join(", ")}\n" \
               "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'.")
    nil
  end
end
