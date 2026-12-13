module AresMUSH
  module Pf2e
    module Lookup

      # An item's card, from the item tables. An item in two tables is one card: its stats from the first
      # table it is in, in TABLES order, and its text from whichever row has it.
      #
      # Scrolls and wands have no row per spell. "Wand of Fireball (rank 3)" is read from the template in
      # `pf2e_spell_items` (`card_by_pattern`), and the compendium lists each template once.
      module ItemCard

        # [ config section, category ], in the order a duplicate's stats are taken.
        TABLES = [
          [ 'pf2e_weapons', 'weapon' ],
          [ 'pf2e_armor', 'armor' ],
          [ 'pf2e_shields', 'shield' ],
          [ 'pf2e_runes', 'rune' ],
          [ 'pf2e_consumables', 'consumable' ],
          [ 'pf2e_gear', 'gear' ],
          [ 'pf2e_bags', 'container' ],
          [ 'pf2e_magicitem', 'magic item' ],
          [ 'pf2e_assistiveitems', 'assistive item' ]
        ].freeze

        # Pairs of tables an item may be in at once. Any other pair is a mistake in the data.
        MERGES = [
          [ 'pf2e_consumables', 'pf2e_magicitem' ],
          [ 'pf2e_runes', 'pf2e_magicitem' ]
        ].freeze

        # The compendium's one entry for each spell item template.
        TEMPLATES = { 'scroll' => 'Scroll', 'wand' => 'Magic Wand' }.freeze

        TEMPLATE_CATEGORY = { 'scroll' => 'consumable', 'wand' => 'magic item' }.freeze

        # Where each kind of fundamental rune is etched.
        FUNDAMENTAL_USAGE = { 'weapon' => 'weapon', 'armor' => 'armor', 'shield' => 'shield' }.freeze

        # What a rune is etched on, as its usage names it.
        RUNE_USAGES = %w{weapon armor shield}.freeze

        # A weapon's or armor's `fundamental` runes: which grade table of `pf2e_fundamental_runes` each reads.
        FUNDAMENTAL_NAMES = {
          'weapon' => { 'potency' => 'potency', 'power' => 'striking' },
          'armor' => { 'potency' => 'potency', 'power' => 'resilient' }
        }.freeze

        def self.tables
          TABLES.map { |section, category| [ section, category, Global.read_config(section) || {} ] }
        end

        def self.entries
          found = merge(tables)

          fundamental(Global.read_config('pf2e_fundamental_runes') || {}).each { |name, row| found[name] ||= row }

          (Global.read_config('pf2e_spell_items') || {}).each do |kind, template|
            next unless TEMPLATES[kind.to_s] && template.is_a?(Hash)

            found[TEMPLATES[kind.to_s]] = template.merge('_category' => TEMPLATE_CATEGORY[kind.to_s], '_template' => kind.to_s)
          end

          dragon_families(found, Dragons.rows).each { |family, row| found[family] ||= row }

          found
        end

        # Every row of `tables` ([ section, category, rows ]) by name, duplicates merged.
        def self.merge(tables)
          found = {}

          tables.each do |section, category, rows|
            rows.each do |name, row|
              next unless row.is_a?(Hash)

              if found[name]
                found[name]['shortdesc'] ||= row['shortdesc'] if row['shortdesc']
                found[name]['_sections'] << section
              else
                found[name] = row.merge('_category' => category, '_section' => section, '_sections' => [ section ])
              end
            end
          end

          found
        end

        # Names in more than one table whose tables MERGES doesn't pair, as { name => [ sections ] }.
        def self.duplicates(tables)
          merge(tables).each_with_object({}) do |(name, row), out|
            sections = row['_sections']
            next if sections.size < 2
            next if sections.size == 2 && MERGES.include?(sections)

            out[name] = sections
          end
        end

        # An item made in a version for each dragon, "Dragonplate (Avarice)", listed once more under its own name with
        # every version's dragon: { "Dragonplate" => its first version's row, marked with the versions }. Found by the
        # dragon's name in brackets, so a new family needs no list kept by hand.
        def self.dragon_families(found, dragons)
          versions = found.keys.each_with_object({}) do |name, out|
            match = name.match(/\A(.+) \(([^()]+)\)\z/)
            next unless match && dragons.key?(match[2])

            (out[match[1]] ||= []) << name
          end

          versions.select { |_family, names| names.size > 1 }.to_h do |family, names|
            names = names.sort
            [ family, found[names.first].merge('_family' => names) ]
          end
        end

        # Each grade of `pf2e_fundamental_runes` as its own item.
        def self.fundamental(table)
          table.each_with_object({}) do |(usage, kinds), out|
            next unless kinds.is_a?(Hash)

            kinds.each_value do |grades|
              next unless grades.is_a?(Hash)

              grades.each_value do |grade|
                next unless grade.is_a?(Hash) && grade['name']

                out[grade['name']] = grade.merge('usage' => FUNDAMENTAL_USAGE[usage.to_s] || usage.to_s,
                                                 '_category' => 'rune', '_section' => 'pf2e_fundamental_runes')
              end
            end
          end
        end

        def self.level(details)
          return template_levels(details).min.to_i if details['_template']

          details['level'].to_i
        end

        def self.template_levels(details)
          (details['ranks'] || {}).values.map { |rank| rank['level'].to_i }
        end

        # How a magic item is used, as its `usage` gives it. Wands, consumables, and ammunition have none, as each is
        # a category of its own.
        MAGIC_ITEM_USAGES = %w{held worn}.freeze

        # A rune also takes a tag for what it's etched on, a weapon or armor whether it's base gear or a specific
        # item, ammunition its own, and a magic item whether it's held or worn, so the compendium and wiki lists can
        # show each alone. Magical ammunition is marked `ammo` (Foundry's item type for it), and precious-material
        # ammunition has its `ammunition` material. An item from the Magical Assistive Items RPP spend, in whatever
        # table, is tagged `assistive-spend`, and every other assistive item `mundane-assistive`.
        def self.tags(details)
          tags = [ details['_category'] ]
          tags << rune_tag(details['usage']) if details['_category'] == 'rune'
          tags << gear_tag(details)
          tags << 'ammunition' if details['ammo'] || details['ammunition']
          tags << 'magical-ammunition' if details['ammo']
          tags << details['usage'] if details['_category'] == 'magic item' && MAGIC_ITEM_USAGES.include?(details['usage'])
          tags << 'staff' if details['staff']
          tags << assistive_tag(details)
          tags.compact
        end

        # "assistive-spend" for an item only the RPP spend gives, "mundane-assistive" for any other assistive item,
        # or nil.
        def self.assistive_tag(details)
          return 'assistive-spend' if AssistiveSpend.gated?(details)

          details['_category'] == 'assistive item' ? 'mundane-assistive' : nil
        end

        # The highest level base gear has: full plate is level 2.
        BASE_GEAR_MAX_LEVEL = 2

        # "base-weapon" or "specific-weapon", "base-armor" or "specific-armor", or nil for anything else. A staff has
        # neither, as its own `staff` tag lists it. The data has no flag for a specific item, so one is anything with
        # runes, a material, or the magical trait, or above base gear's levels (Singing Sword has none of the rest).
        def self.gear_tag(details)
          category = details['_category']
          return nil unless [ 'weapon', 'armor' ].include?(category) && !details['staff']

          traits = Array(details['traits']).map { |trait| trait.to_s.downcase }
          specific = details['runes'] || details['unarmed_runes'] || details['material'] || traits.include?('magical') ||
                     details['level'].to_i > BASE_GEAR_MAX_LEVEL

          "#{specific ? 'specific' : 'base'}-#{category}"
        end

        # "weapon-rune", "armor-rune" or "shield-rune", from a usage like "melee-weapon" or "light-armor", or nil.
        def self.rune_tag(usage)
          found = RUNE_USAGES.find { |one| usage.to_s.include?(one) }

          found && "#{found}-rune"
        end

        def self.row(name, details)
          [ 'item', name, level(details), Lookup.action_code(details['activate']), Lookup.rarity(details),
            Lookup.trait_keys(details), tags(details) ]
        end

        def self.card(name, details)
          return template_card(name, details) if details['_template']

          after = details['_family'] ? family_table(details['_family']) : Text.to_html(details['affliction'])

          Lookup.card_hash('item', name,
                           :label => "Item #{level(details)}",
                           :actions => Lookup.actions_html(details['activate']),
                           :rarity => Lookup.rarity(details),
                           :traits => Lookup.trait_names(details),
                           :stats => stats(details, name),
                           :body => Text.to_html(details['shortdesc'], :link_spells => true),
                           :after => after)
        end

        # A dragon family's versions, each with its dragon's facts and a link to its card.
        def self.family_table(names)
          rows = names.map do |name|
            dragon = name[/\(([^()]+)\)\z/, 1]
            facts = Dragons.facts(dragon) || {}
            cells = [ Lookup.link('item', name, dragon), *Dragons::FACTS.map { |key| CGI.escapeHTML(facts[key].to_s) } ]
            "<tr>#{cells.map { |cell| "<td>#{cell}</td>" }.join}</tr>"
          end

          head = [ 'Dragon', *Dragons::HEADINGS ].map { |one| "<th>#{one}</th>" }.join

          "<table class=\"pf2-card-ranks\"><tr>#{head}</tr>#{rows.join}</table>"
        end

        def self.stats(details, name = nil)
          common = [
            [ 'Price', Lookup.price(details['price']) ],
            [ 'Bulk', Lookup.bulk(details['bulk']) ]
          ]

          dragon = !details['_family'] && name.to_s[/\(([^()]+)\)\z/, 1]
          common << [ 'Dragon', CGI.escapeHTML(Dragons.line(dragon).to_s) ] if dragon

          specific = case details['_category']
                     when 'weapon' then weapon(details)
                     when 'armor' then armor(details)
                     when 'shield' then shield(details)
                     when 'rune' then [ [ 'Usage', usage(details['usage']) ] ]
                     when 'container' then [ [ 'Capacity', capacity(details) ] ]
                     else []
                     end

          common + specific + bomb(details) + spells(details)
        end

        def self.weapon(details)
          damage = "#{dice(details['wp_damage'])} #{details['wp_damage_type']}".strip
          damage += " (#{dice(details['wp_damage_2h'])} two-handed)" if details['wp_damage_2h']
          ranged = details['wp_type'].to_s == 'ranged' || details['range'].to_i.positive?

          [
            [ 'Hands', details['hands'].to_s ],
            [ 'Damage', CGI.escapeHTML(damage) ],
            [ 'Category', CGI.escapeHTML(details['category'].to_s.capitalize) ],
            [ 'Group', CGI.escapeHTML(details['group'].to_s) ],
            [ 'Range', ranged && details['range'].to_i.positive? ? "#{details['range']} feet" : nil ],
            [ 'Reload', ranged && details['reload'] ? details['reload'].to_s : nil ],
            [ 'Runes', runes('weapon', details['runes']) ]
          ]
        end

        def self.armor(details)
          [
            [ 'Category', CGI.escapeHTML(details['category'].to_s.capitalize) ],
            [ 'Group', CGI.escapeHTML(details['group'].to_s) ],
            [ 'AC Bonus', Lookup.signed(details['ac_bonus']) ],
            [ 'Dex Cap', details.key?('dex_cap') && details['category'].to_s != 'unarmored' ? Lookup.signed(details['dex_cap']) : nil ],
            [ 'Strength', details['min_str'].to_i.positive? ? Lookup.signed((details['min_str'].to_i - 10) / 2) : nil ],
            [ 'Check Penalty', details['check_penalty'].to_i.zero? ? nil : Lookup.signed(details['check_penalty']) ],
            [ 'Speed Penalty', details['speed_penalty'].to_i.zero? ? nil : "#{Lookup.signed(details['speed_penalty'])} feet" ],
            [ 'Runes', runes('armor', details['runes']) ]
          ]
        end

        def self.shield(details)
          hp = details['hp'].to_i

          [
            [ 'AC Bonus', Lookup.signed(details['ac_bonus']) ],
            [ 'Hardness', details['hardness'].to_s ],
            [ 'HP (BT)', hp.positive? ? "#{hp} (#{hp / 2})" : nil ],
            [ 'Speed Penalty', details['speed_penalty'].to_i.zero? ? nil : "#{Lookup.signed(details['speed_penalty'])} feet" ]
          ]
        end

        # "d10" to "1d10"; a fixed number stays as it is.
        def self.dice(value)
          text = value.to_s

          text.start_with?('d') ? "1#{text}" : text
        end

        # A weapon's or armor's fundamental runes, by name.
        def self.runes(usage, value)
          return nil unless value.is_a?(Hash) && value['fundamental'].is_a?(Hash)

          table = Global.read_config('pf2e_fundamental_runes', usage) || {}

          names = value['fundamental'].map do |slot, grade|
            grades = table[FUNDAMENTAL_NAMES.dig(usage, slot.to_s)] || {}
            row = grades[grade] || grades[grade.to_s] || grades[grade.to_i]
            row.is_a?(Hash) ? row['name'] : nil
          end

          names.compact.map { |one| Lookup.link('item', one) }.join(', ')
        end

        # "piercing-or-slashing-melee-weapon" to "etched onto a piercing or slashing melee weapon".
        def self.usage(value)
          words = value.to_s.tr('-', ' ').strip
          return nil if words.empty?

          article = words =~ /(weapon|shield)\z/ ? 'a ' : ''

          "etched onto #{article}#{words}"
        end

        def self.capacity(details)
          size = if details['max_items']
                   count = details['max_items'].to_i
                   "#{count} item#{count == 1 ? '' : 's'}"
                 elsif details['capacity'].to_i.positive?
                   "#{details['capacity']} Bulk"
                 end
          return nil unless size

          size += ", each of #{Lookup.bulk(details['max_item_bulk'])} Bulk or less" if details['max_item_bulk']
          free = details['bulk_bonus'].to_i
          size += "; the first #{free} Bulk inside doesn't count against your Bulk limit" if free.positive?

          size
        end

        def self.bomb(details)
          bomb = details['bomb']
          return [] unless bomb.is_a?(Hash)

          type = bomb['damage_type']
          parts = [ "#{bomb['dice'] || 1}#{bomb['die']} #{type}".strip ]
          parts << "#{bomb['persistent']} persistent #{bomb['persistent_type'] || type}" if bomb['persistent']
          parts << "#{bomb['splash']} #{type} splash" if bomb['splash']

          [
            [ 'Damage', CGI.escapeHTML(parts.join(', ')) ],
            [ 'Range', bomb['range'] ? "#{bomb['range']} feet" : nil ]
          ]
        end

        # A staff's spells by rank, a wand's spell, and the spells an item like a feather fan contains.
        def self.spells(details)
          out = []

          if details['staff'].is_a?(Hash)
            ranks = (details['staff']['spells'] || {}).map do |rank, names|
              label = rank.to_s.casecmp?('cantrip') ? 'Cantrip' : Lookup.ordinal(rank)
              "<strong>#{label}</strong> #{Lookup.spell_links(names)}"
            end
            out << [ 'Spells', ranks.join('; ') ]
          end

          if details['spell']
            rank = details['spell_rank'] ? " (#{Lookup.ordinal(details['spell_rank'])} rank)" : ''
            out << [ 'Spell', "#{Lookup.link('spell', details['spell'], details['spell'].to_s.downcase)}#{rank}" ]
          end

          if details['holds'].is_a?(Hash)
            names = Array(details['holds']['spells']).map { |one| one.is_a?(Hash) ? one['name'] : one }
            out << [ 'Spells', Lookup.spell_links(names) ]
          end

          out
        end

        # ------------------------------------------------------------------------------
        # Scrolls and wands

        # The compendium's entry for a template: its text and a table of level and price by rank.
        def self.template_card(name, details)
          rows = (details['ranks'] || {}).sort_by { |rank, _| rank.to_i }.map do |rank, row|
            "<tr><td>#{Lookup.ordinal(rank)}</td><td>#{row['level']}</td><td>#{Lookup.price(row['price'])}</td></tr>"
          end

          table = "<table class=\"pf2-card-ranks\"><tr><th>Spell Rank</th><th>Level</th><th>Price</th></tr>#{rows.join}</table>"

          Lookup.card_hash('item', name,
                           :label => "Item #{level(details)}+",
                           :rarity => Lookup.rarity(details),
                           :traits => Lookup.trait_names(details),
                           :stats => [ [ 'Bulk', Lookup.bulk(details['bulk']) ] ],
                           :body => Text.to_html(details['shortdesc']),
                           :after => table)
        end

        # A scroll or wand named for its spell and rank, as `Pf2e::SpellItems` names it, or nil.
        def self.card_by_pattern(name)
          (Global.read_config('pf2e_spell_items') || {}).each do |kind, template|
            next unless TEMPLATES[kind.to_s] && template.is_a?(Hash) && template['name']

            match = name.to_s.strip.match(pattern(template['name']))
            next unless match

            spell = Lookup.canonical('spell', match[:spell])
            row = (template['ranks'] || {}).find { |rank, _| rank.to_i == match[:rank].to_i }&.last
            next unless spell && row

            return spell_item_card(kind.to_s, template, spell, match[:rank].to_i, row)
          end

          nil
        end

        def self.pattern(name)
          parts = name.split(/(%\{spell\}|%\{rank\})/).map do |part|
            case part
            when '%{spell}' then '(?<spell>.+)'
            when '%{rank}' then '(?<rank>\d+)'
            else Regexp.escape(part)
            end
          end

          /\A#{parts.join}\z/i
        end

        def self.spell_item_card(kind, template, spell, rank, row)
          name = template['name'].gsub('%{spell}', spell).gsub('%{rank}', rank.to_s)
          spell_link = Lookup.link('spell', spell, spell.downcase)

          Lookup.card_hash('item', name,
                           :label => "Item #{row['level']}",
                           :rarity => Lookup.rarity(template),
                           :traits => Lookup.trait_names(template),
                           :stats => [
                             [ 'Price', Lookup.price(row['price']) ],
                             [ 'Bulk', Lookup.bulk(template['bulk']) ],
                             [ 'Spell', "#{spell_link} (#{Lookup.ordinal(rank)} rank)" ],
                             [ 'Item', Lookup.link('item', TEMPLATES[kind]) ]
                           ],
                           :body => Text.to_html(template['shortdesc']))
        end
      end
    end
  end
end
