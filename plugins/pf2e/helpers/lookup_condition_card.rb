module AresMUSH
  module Pf2e
    module Lookup

      # A condition's card, from `pf2e_conditions`: its name and its rules text. A condition has no level, action cost,
      # or traits, so its card has no label, icons, trait row, or stat lines. The text is the `description`, and the
      # one-line `short_descr` stands in for a condition that has none.
      module ConditionCard

        def self.entries
          (Global.read_config('pf2e_conditions') || {}).select { |_name, details| details.is_a?(Hash) }
        end

        def self.row(name, details)
          [ 'condition', name, nil, nil, Lookup.rarity(details), [], [] ]
        end

        def self.card(name, details)
          text = details['description'].to_s.strip
          text = details['short_descr'].to_s if text.empty?

          Lookup.card_hash('condition', name,
                           :rarity => Lookup.rarity(details),
                           :body => Text.to_html(text))
        end
      end
    end
  end
end
