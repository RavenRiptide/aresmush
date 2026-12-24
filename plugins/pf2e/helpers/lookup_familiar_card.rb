module AresMUSH
  module Pf2e
    module Lookup

      # The familiar half of the minion cards: each specific familiar in `pf2e_specific_familiars`, with its own special
      # abilities on its card, and each familiar, master and patron ability in `pf2e_familiar_abilities`.
      module FamiliarCard

        SPECIFIC = 'specific familiar'.freeze

        # An ability's `kind`, as its tag and its card's label.
        KINDS = {
          'familiar' => [ 'familiar ability', 'Familiar Ability' ],
          'master' => [ 'master ability', 'Master Ability' ],
          'patron' => [ 'patron familiar ability', 'Patron Familiar Ability' ]
        }.freeze

        # The part of each entry, for MinionCard: { name => details marked with `_part` and `_tags` }.
        def self.entries
          found = {}

          (Global.read_config('pf2e_specific_familiars') || {}).each do |name, details|
            found[name.to_s] = details.merge('_part' => SPECIFIC, '_tags' => [ SPECIFIC ]) if details.is_a?(Hash)
          end

          (Global.read_config('pf2e_familiar_abilities') || {}).each do |name, details|
            next unless details.is_a?(Hash) && KINDS.key?(details['kind'].to_s)

            tag = KINDS[details['kind'].to_s].first
            found[name.to_s] = details.merge('_part' => tag, '_tags' => [ tag ])
          end

          found
        end

        def self.part?(details)
          details['_part'] == SPECIFIC || KINDS.values.any? { |tag, _label| tag == details['_part'] }
        end

        def self.card(name, details)
          details['_part'] == SPECIFIC ? specific_card(name, details) : ability_card(name, details)
        end

        # A specific familiar's traits, and minion, which every familiar has.
        def self.traits(details)
          details['_part'] == SPECIFIC ? (Lookup.trait_keys(details) + [ 'minion' ]).uniq : []
        end

        # ------------------------------------------------------------------------------------------------
        # A specific familiar
        # ------------------------------------------------------------------------------------------------

        def self.specific_card(name, details)
          stats = [
            [ 'Required Number of Abilities', details['uses'].to_s ],
            [ 'Granted Abilities', granted(details) ],
            [ 'Prerequisites', prerequisites(details['prereq']) ]
          ]

          Lookup.card_hash('minion', name,
                           :label => 'Specific Familiar',
                           :traits => traits(details).map { |one| Lookup.trait_name(one) },
                           :stats => stats,
                           :body => specials(name, details))
        end

        # The abilities it gives, linked, then the one Porter chooses: "Construct, Darkvision, ..., and one of Item
        # Delivery or Valet".
        def self.granted(details)
          links = Array(details['abilities']).map { |one| Lookup.link('minion', one) }
          porter = Array(details['porter'])
          links << "one of #{porter.map { |one| Lookup.link('minion', one) }.join(' or ')}" unless porter.empty?

          links.join(', ')
        end

        # Each special ability under its name in bold. Its text names the familiar as `%{name}`, which the card
        # reads as "the homunculus"; a special whose text holds a choice made for one familiar (`%{language}`) has
        # its card's own words in `compendium_specials`.
        def self.specials(name, details)
          words = details['compendium_specials'] || {}

          (details['specials'] || {}).map do |special, text|
            text = words[special] || text
            html = Text.link_rules(Text.inline(named(text.to_s, name)))
            "<p><strong>#{CGI.escapeHTML(special.to_s)}</strong> #{html}</p>"
          end.join
        end

        def self.named(text, name)
          called = name.to_s.downcase

          text.gsub(/(\A|[.!?] +)%\{name\}/) { "#{$1}The #{called}" }.gsub('%{name}', "the #{called}")
        end

        # ------------------------------------------------------------------------------------------------
        # An ability
        # ------------------------------------------------------------------------------------------------

        def self.ability_card(name, details)
          stats = [
            [ 'Prerequisites', [ pool_feat(details['pool']), prerequisites(details['prereq']) ].reject(&:empty?).join('; ') ],
            [ 'Patron', CGI.escapeHTML(details['patron'].to_s) ],
            [ 'Frequency', CGI.escapeHTML(frequency(details['frequency']).to_s) ]
          ]

          Lookup.card_hash('minion', name,
                           :label => KINDS[details['kind'].to_s].last,
                           :actions => Lookup.actions_html(details['actions']),
                           :stats => stats,
                           :body => Text.link_rules(Text.to_html(text(details['shortdesc']), :leaders => true)))
        end

        # Foundry's text, without the line naming one of its effects ("Effect: Familiar of Keen Senses"), which means
        # nothing on a card.
        def self.text(value)
          value.to_s.sub(ActionCard::EFFECT_REFERENCE, '').strip
        end

        # "1/day" is "once per day", and "1/PT10M" "once every 10 minutes".
        def self.frequency(value)
          max, per = value.to_s.split('/', 2)
          return nil if per.to_s.empty?

          Lookup.frequency('max' => max.to_i, 'per' => per)
        end

        # The feat that opens an ability's pool (`pool: leshy` is Leshy Familiar Secrets, whose `familiar_pool` is leshy),
        # linked to its card; '' when the ability has no pool or no feat opens it.
        def self.pool_feat(pool)
          return '' if pool.to_s.empty?

          feat = (Global.read_config('pf2e_feats') || {}).find { |_name, info| info.is_a?(Hash) && info['familiar_pool'].to_s == pool.to_s }
          feat ? Lookup.link('feat', feat.first) : ''
        end

        # A prerequisites hash in words, an ability or specific familiar it names linked to its card.
        def self.prerequisites(prereq)
          return '' unless prereq.is_a?(Hash)

          prereq.map { |kind, wanted| prerequisite(kind.to_s, wanted) }.compact.join('; ')
        end

        def self.prerequisite(kind, wanted)
          case kind
          when 'abilities' then Array(wanted).map { |one| Lookup.link('minion', one) }.join(', ')
          when 'specific' then "a specific familiar: #{Lookup.link('minion', wanted.to_s)}"
          when 'level' then "level #{wanted.to_i}"
          when 'trait' then "a familiar with the #{CGI.escapeHTML(wanted.to_s)} trait"
          when 'slot_rank' then "able to cast #{Lookup.ordinal(wanted)}-rank spells from spell slots"
          when 'feature' then "the #{CGI.escapeHTML(wanted.to_s)} class feature"
          when 'has_focus_pool' then 'a focus pool'
          when 'cantrips' then 'you prepare cantrips or have them in a repertoire'
          when 'innate_ancestry_spell' then 'an innate spell from an ancestry feat'
          end
        end
      end
    end
  end
end
