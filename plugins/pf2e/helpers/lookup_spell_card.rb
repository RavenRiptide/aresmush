module AresMUSH
  module Pf2e
    module Lookup

      # A spell's card, from `pf2e_spells`.
      module SpellCard

        def self.entries
          (Global.read_config('pf2e_spells') || {}).select { |_name, details| details.is_a?(Hash) }
        end

        # The rank the data gives, or nil. Most cantrips give none: their `base_level` is the word "cantrip".
        def self.given_rank(details)
          level = details['base_level']

          level.to_s =~ /\A\d+\z/ ? level.to_i : nil
        end

        def self.cantrip?(details)
          traits(details).include?('cantrip') || details['base_level'].to_s.casecmp?('cantrip')
        end

        # A spell's place in a list. Cantrips are a group of their own at 0, before rank 1, whatever rank they give.
        def self.rank(details)
          cantrip?(details) ? 0 : (given_rank(details) || 1)
        end

        def self.traits(details)
          Array(details['traits']).map { |one| one.to_s.downcase }
        end

        # "Spell 3", "Focus 1", or "Cantrip", with the cantrip's rank only where the data gives one.
        def self.label(details)
          return "Focus #{given_rank(details) || 1}" if traits(details).include?('focus')
          return [ 'Cantrip', given_rank(details) ].compact.join(' ') if cantrip?(details)

          "Spell #{rank(details)}"
        end

        def self.traditions(details)
          Array(details['tradition']).map { |one| one.to_s.downcase }
        end

        def self.row(name, details)
          tags = traditions(details)
          tags << details['defense'].to_s.downcase if details['defense']

          [ 'spell', name, rank(details), Lookup.action_code(details['actions']), Lookup.rarity(details),
            Lookup.trait_keys(details), tags ]
        end

        def self.text(value)
          value.is_a?(Array) ? value.join(', ') : value.to_s
        end

        def self.card(name, details)
          stats = [
            [ 'Traditions', traditions(details).join(', ') ],
            [ 'Cast', Lookup.cast_html(details['actions']) ],
            [ 'Trigger', Text.inline(text(details['trigger'])) ],
            [ 'Requirements', Text.inline(text(details['requirements'])) ],
            [ 'Range', CGI.escapeHTML(text(details['range'])) ],
            [ 'Area', CGI.escapeHTML(text(details['area'])) ],
            [ 'Targets', CGI.escapeHTML(text(details['target'])) ],
            [ 'Defense', CGI.escapeHTML(text(details['defense'])) ],
            [ 'Duration', CGI.escapeHTML(text(details['duration'])) ]
          ]

          Lookup.card_hash('spell', name,
                           :label => label(details),
                           :actions => Lookup.actions_html(details['actions']),
                           :rarity => Lookup.rarity(details),
                           :traits => Lookup.trait_names(details),
                           :stats => stats,
                           :body => Text.to_html(details['effect'], :link_spells => true),
                           :after => Text.to_html(details['heighten'], :link_spells => true))
        end
      end
    end
  end
end
