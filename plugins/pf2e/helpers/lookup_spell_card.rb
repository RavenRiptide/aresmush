module AresMUSH
  module Pf2e
    module Lookup

      # A spell's card, from `pf2e_spells`.
      module SpellCard

        def self.entries
          (Global.read_config('pf2e_spells') || {}).select { |_name, details| details.is_a?(Hash) }
        end

        # The rank the data gives, or nil. A cantrip's `base_level` is the word "cantrip".
        def self.given_rank(details)
          level = details['base_level']

          level.to_s =~ /\A\d+\z/ ? level.to_i : nil
        end

        def self.cantrip?(details)
          traits(details).include?('cantrip') || details['base_level'].to_s.casecmp?('cantrip')
        end

        # A cantrip's own rank: 1, or `cantrip_rank` for the few that start higher, such as Allegro at 7. It is
        # kept apart from `base_level` because the magic code reads any number there as a ranked spell.
        def self.cantrip_rank(details)
          (details['cantrip_rank'] || 1).to_i
        end

        # A spell's place in a list. Cantrips are a group of their own at 0, before rank 1, whatever their rank.
        def self.rank(details)
          cantrip?(details) ? 0 : (given_rank(details) || 1)
        end

        def self.traits(details)
          Array(details['traits']).map { |one| one.to_s.downcase }
        end

        # "Spell 3", "Focus 1", or "Cantrip 1", as Archives of Nethys labels them.
        def self.label(details)
          return "Focus #{given_rank(details) || 1}" if traits(details).include?('focus')
          return "Cantrip #{cantrip_rank(details)}" if cantrip?(details)

          "Spell #{rank(details)}"
        end

        def self.traditions(details)
          Array(details['tradition']).map { |one| one.to_s.downcase }
        end

        # A cantrip's row ends with its own rank, for the lists to show and to order cantrips by.
        def self.row(name, details)
          tags = traditions(details)
          tags << details['defense'].to_s.downcase if details['defense']

          row = [ 'spell', name, rank(details), Lookup.action_code(details['actions']), Lookup.rarity(details),
                  Lookup.trait_keys(details), tags ]
          row << cantrip_rank(details) if cantrip?(details)
          row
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
