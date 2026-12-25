module AresMUSH
  module Pf2e
    module Lookup

      # An action's card, from the `from: action` rows of `pf2e_actions`. A feat's own action row is the
      # feat's card, so it isn't listed here. An action card has no label.
      module ActionCard

        LIFTED = [ 'Frequency', 'Trigger', 'Requirements', 'Cost' ].freeze

        def self.entries
          (Global.read_config('pf2e_actions') || {}).select do |_name, details|
            details.is_a?(Hash) && details['from'] == 'action'
          end
        end

        def self.cost(details)
          case details['type']
          when 'reaction' then 'reaction'
          when 'free' then 'free'
          when 'action' then details['cost']
          end
        end

        def self.row(name, details)
          tags = [ details['category'] ].compact.map { |one| one.to_s.downcase }

          [ 'action', name, nil, Lookup.action_code(cost(details)), Lookup.rarity(details),
            Lookup.trait_keys(details), tags ]
        end

        # A line naming one of Foundry's effects ("Effect: Aid"), which means nothing on a card.
        EFFECT_REFERENCE = /(?:%r)?Effect: [^.%]+\z/i

        def self.card(name, details)
          lifted, rest = Text.lift_plain(details['description'].to_s.sub(EFFECT_REFERENCE, ''), LIFTED)
          lifted = lifted.to_h
          frequency = lifted['Frequency'] || (details['frequency'] ? Lookup.frequency(details['frequency']) : nil)

          # A cost of more than one icon ("1 to 3") goes on an Actions line, as a spell's goes on its Cast line.
          stats = [
            [ 'Actions', Lookup.cast_html(cost(details)) ],
            [ 'Frequency', Text.inline(frequency) ],
            [ 'Cost', Text.inline(lifted['Cost']) ],
            [ 'Trigger', Text.inline(lifted['Trigger']) ],
            [ 'Requirements', Text.inline(lifted['Requirements']) ]
          ]

          Lookup.card_hash('action', name,
                           :actions => Lookup.actions_html(cost(details)),
                           :rarity => Lookup.rarity(details),
                           :traits => Lookup.trait_names(details),
                           :stats => stats,
                           :body => Text.to_html(rest, :leaders => true, :link_spells => true))
        end
      end
    end
  end
end
