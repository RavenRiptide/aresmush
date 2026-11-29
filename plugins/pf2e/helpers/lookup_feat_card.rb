module AresMUSH
  module Pf2e
    module Lookup

      # A feat's card, from `pf2e_feats`. Its action cost is the feat's own `actions`, or the cost of the
      # action row the feat gives (`pf2e_actions`, `from: feat`).
      module FeatCard

        # The lines a feat's text may open with, moved into the card's stats.
        LIFTED = [ 'Frequency', 'Trigger', 'Requirements', 'Cost' ].freeze

        # The prerequisites whose values name feats or spells, and the kind of card each links to.
        LINKED_PREREQS = {
          'feat' => 'feat', 'orfeat' => 'feat', 'focus_spell' => 'spell', 'repertoire_spell' => 'spell'
        }.freeze

        def self.entries
          (Global.read_config('pf2e_feats') || {}).select { |_name, details| details.is_a?(Hash) }
        end

        def self.level(details)
          prereq = details['prereq']

          prereq.is_a?(Hash) ? prereq['level'].to_i : 0
        end

        def self.action_cost(name, details)
          return details['actions'] if details['actions']

          row = Global.read_config('pf2e_actions', name)
          return nil unless row.is_a?(Hash) && row['from'] == 'feat'

          case row['type']
          when 'reaction' then 'reaction'
          when 'free' then 'free'
          when 'action' then row['cost']
          end
        end

        def self.row(name, details)
          tags = Array(details['feat_type']).map { |one| one.to_s.downcase }

          [ 'feat', name, level(details), Lookup.action_code(action_cost(name, details)), Lookup.rarity(details),
            Lookup.trait_keys(details), tags ]
        end

        # The Prerequisites line, in the words `feat/info` uses, with the feats and spells it names linked.
        def self.prerequisites(details)
          prereq = details['prereq']
          return '' unless prereq.is_a?(Hash)

          Pf2e.prereq_lines(prereq, details['assoc_charclass']).map do |key, phrase|
            kind = LINKED_PREREQS[key]
            kind ? link_names(phrase, kind, Array(prereq[key])) : CGI.escapeHTML(phrase)
          end.join('; ')
        end

        # The phrase escaped, each of `names` in it a link. The longest name is tried first, so "Animal
        # Companion (Ranger)" isn't read as "Animal Companion".
        def self.link_names(phrase, kind, names)
          names = names.map(&:to_s).reject(&:empty?).sort_by { |one| -one.size }
          return CGI.escapeHTML(phrase) if names.empty?

          pattern = /#{names.map { |one| Regexp.escape(one) }.join('|')}/i

          pieces = phrase.split(/(#{pattern.source})/i)
          pieces.map.with_index do |piece, i|
            i.odd? ? Lookup.link(kind, piece, piece) : CGI.escapeHTML(piece)
          end.join
        end

        def self.card(name, details)
          lifted, rest = Text.lift_bold(details['shortdesc'], LIFTED)
          lifted = lifted.to_h

          stats = [
            [ 'Prerequisites', prerequisites(details) ],
            [ 'Archetype', CGI.escapeHTML(Array(details['assoc_archetype']).join(', ')) ],
            [ 'Frequency', Text.inline(lifted['Frequency'] || details['frequency']) ],
            [ 'Trigger', Text.inline(lifted['Trigger'] || details['trigger']) ],
            [ 'Requirements', Text.inline(lifted['Requirements'] || details['requirements']) ],
            [ 'Cost', Text.inline(lifted['Cost']) ]
          ]

          Lookup.card_hash('feat', name,
                           :label => "Feat #{level(details)}",
                           :actions => Lookup.actions_html(action_cost(name, details)),
                           :rarity => Lookup.rarity(details),
                           :traits => Lookup.trait_names(details),
                           :stats => stats,
                           :body => Text.to_html(rest, :link_spells => true))
        end
      end
    end
  end
end
