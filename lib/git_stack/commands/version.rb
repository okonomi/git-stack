# frozen_string_literal: true

module GitStack
  module Commands
    class Version < Command
      def needs_repo? = false

      def run
        puts "#{PROG} #{VERSION}"
        return unless RUBY_ENGINE == "spinel"

        # 12 characters, matching `spinel --version`'s short rev.
        rev = SPINEL_REF.empty? ? "unknown" : SPINEL_REF[0...12]
        puts "built with spinel #{rev}"
        nil
      end
    end
  end
end
