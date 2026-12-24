module AresMUSH
  module Pf2e
    module Lookup

      # A minion's card. From `pf2e_animal_companions`: each animal companion type's template as the book prints it,
      # each stage a companion advances through ("Mature Animal Companion"), and each specialization. A type shows
      # its raw numbers, never a companion's at some level: the companion sheet works those out. Familiars and their
      # abilities are FamiliarCard's. A minion has no level, and its action costs are on its card but not its row.
      #
      # The row's tags say which part of the kind it is: an animal companion, a specific familiar, a master ability.
      module MinionCard

        TYPE = 'animal companion'.freeze
        STAGE = 'companion advancement'.freeze
        SPECIALIZATION = 'specialization'.freeze

        ATTRIBUTES = [ [ 'Strength', 'Str' ], [ 'Dexterity', 'Dex' ], [ 'Constitution', 'Con' ],
                       [ 'Intelligence', 'Int' ], [ 'Wisdom', 'Wis' ], [ 'Charisma', 'Cha' ] ].freeze

        # Every entry by its card name, each marked with which of the three it is.
        def self.entries
          catalogue = Global.read_config('pf2e_animal_companions') || {}
          found = {}

          each_hash(catalogue['types']) { |name, details| found[name] = details.merge('_part' => TYPE) }
          each_hash(catalogue['stages']) do |stage, details|
            found["#{stage.capitalize} Animal Companion"] = details.merge('_part' => STAGE)
          end
          each_hash(catalogue['specializations']) { |name, details| found[name] = details.merge('_part' => SPECIALIZATION) }

          found.merge(FamiliarCard.entries)
        end

        def self.each_hash(section)
          (section || {}).each { |name, details| yield name.to_s, details if details.is_a?(Hash) }
        end

        def self.row(name, details)
          type = details['_part'] == TYPE
          traits = type ? traits(details) : FamiliarCard.traits(details)

          [ 'minion', name, nil, nil, type ? Lookup.rarity(details) : 'common', traits, details['_tags'] || [ details['_part'] ] ]
        end

        # Its own traits and minion, which every companion has.
        def self.traits(details)
          (Lookup.trait_keys(details) + [ 'minion' ]).uniq
        end

        def self.card(name, details)
          return FamiliarCard.card(name, details) if FamiliarCard.part?(details)

          case details['_part']
          when TYPE then type_card(name, details)
          when STAGE then Lookup.card_hash('minion', name, :label => 'Advancement', :body => text(details['description']))
          else
            Lookup.card_hash('minion', name, :label => 'Specialization', :stats => [ [ 'Only For', only_for(details) ] ],
                                             :body => text(details['description']))
          end
        end

        def self.type_card(name, details)
          stats = [
            [ 'Size', CGI.escapeHTML(size(details)) ],
            [ 'Melee', melee(details) ],
            [ ATTRIBUTES.first.last, attributes(details) ],
            [ 'Hit Points', details['hp'].to_s ],
            [ 'Skill', CGI.escapeHTML(details['skill'].to_s) ],
            [ 'Senses', CGI.escapeHTML(Array(details['senses']).join(', ')) ],
            [ 'Speed', CGI.escapeHTML(speeds(details)) ],
            [ 'Special', special(details) ],
            [ 'Support Benefit', Text.link_rules(Text.inline(details['support'])) ],
            [ 'Advanced Maneuver', CGI.escapeHTML(((details['maneuver'] || {})['name']).to_s) ]
          ]

          Lookup.card_hash('minion', name,
                           :label => 'Animal Companion',
                           :rarity => Lookup.rarity(details),
                           :traits => traits(details).map { |one| Lookup.trait_name(one) },
                           :stats => stats,
                           :body => maneuver(details['maneuver']))
        end

        # "Medium or Large" for a type whose size is chosen.
        def self.size(details)
          sizes = Array(details['sizes'])

          sizes.empty? ? details['size'].to_s : sizes.join(' or ')
        end

        # One line for each attack: "[1] jaws (finesse), **Damage** 1d6 piercing plus 1d4 poison".
        def self.melee(details)
          Array(details['attacks']).map do |attack|
            traits = Array(attack['traits'])
            damage = "1#{attack['die']} #{attack['damage_type']}"
            extra = attack['extra']
            damage += " plus #{extra['dice'] || 1}#{extra['die']} #{extra['damage_type']}" if extra.is_a?(Hash)

            words = attack['name'].to_s.downcase
            words += " (#{traits.join(', ')})" unless traits.empty?
            "#{Text.icon('1')} #{CGI.escapeHTML(words)}, <strong>Damage</strong> #{CGI.escapeHTML(damage)}"
          end.join('<br>')
        end

        # The line Archives of Nethys prints, "**Str** +3, **Dex** +2, ... **Cha** +0", with a true minus sign. Its
        # stat label is "Str", so this is the rest: "+3, **Dex** +2, ...".
        def self.attributes(details)
          held = details['attributes'] || {}
          shown = ATTRIBUTES.map { |attribute, short| [ short, Lookup.signed(held[attribute]) ] }

          ([ shown.first.last ] + shown.drop(1).map { |short, value| "<strong>#{short}</strong> #{value}" }).join(', ')
        end

        # "40 feet, climb 25 feet", or "swim 40 feet" for a type with no land Speed.
        def self.speeds(details)
          (details['speeds'] || {}).map do |kind, feet|
            kind.to_s == 'land' ? "#{feet} feet" : "#{kind} #{feet} feet"
          end.join(', ')
        end

        # The mount special, then whatever else the type has.
        def self.special(details)
          parts = []
          parts << 'Mount.' if details['mount'] == true
          parts << Text.link_rules(Text.inline(details['special'])) unless details['special'].to_s.strip.empty?

          parts.join(' ')
        end

        # Its advanced maneuver, under a heading of its name, actions and traits. The stat lines name it as Archives of
        # Nethys does.
        def self.maneuver(found)
          return '' unless found.is_a?(Hash) && !found['name'].to_s.empty?

          traits = Array(found['traits'])
          heading = "<strong>#{CGI.escapeHTML(found['name'].to_s)}</strong> #{Lookup.actions_html(found['actions'])}"
          heading += " (#{CGI.escapeHTML(traits.join(', '))})" unless traits.empty?
          frequency = found['frequency'] ? "<p><strong>Frequency</strong> #{CGI.escapeHTML(found['frequency'].to_s)}</p>" : ''

          "<p>#{heading.strip}</p>#{frequency}#{text(found['description'])}"
        end

        def self.only_for(details)
          Array(details['only_for']).map { |feat| Lookup.link('feat', feat) }.join(', ')
        end

        # Rules text, its conditions and actions linked.
        def self.text(value)
          Text.link_rules(Text.to_html(value.to_s, :leaders => true))
        end
      end
    end
  end
end
