module AresMUSH
  module Pf2e

    # What committing a chargen stage reports while it sets the character up. The commit helpers add to it
    # and print nothing, so a commit works with no client; the game prints the list in order, and the portal
    # picks out the notices it has its own wording for.
    #
    # Each entry is rendered text and a kind:
    #
    #   progress  - a step of the setup ("Setting up your skills..."), which only the game shows
    #   notice    - something the player should know, such as a background with no skills to set
    #   choices   - the feat choices the commit opened, with their names in `options`
    class ChargenNotices

      def initialize
        @entries = []
      end

      def progress(text)
        add(text, 'progress')
      end

      def notice(text)
        add(text, 'notice')
      end

      def choices(text, names)
        add(text, 'choices', 'options' => Array(names))
      end

      # Messages a helper has already rendered, each a notice.
      def concat(texts)
        Array(texts).each { |text| notice(text) }
        self
      end

      def to_a
        @entries.map(&:dup)
      end

      def texts
        @entries.map { |entry| entry['text'] }
      end

      def empty?
        @entries.empty?
      end

      private

      def add(text, kind, extra = {})
        @entries << { 'text' => text.to_s, 'kind' => kind }.merge(extra)
        self
      end
    end
  end
end
