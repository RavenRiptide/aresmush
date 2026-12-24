module AresMUSH
  module Pf2e

    # Wiki tags that draw from the Pathfinder Compendium, so a wiki page shows the rules the game plays by:
    #
    #   [[pf2 spell=Fireball]]                                      the full card
    #   [[pf2link spell=Haste]], [[pf2link spell=Haste text=hasted]] a link that opens the card in the page
    #   [[pf2list kind=spell tradition=arcane rank=3 style=cards]]  every match, as cards or a table of links
    #   [[pf2list kind=feat skill=acrobatics level=1-7]]            a skill's feats, by their assoc_skill
    #   [[pf2list kind=action skill=acrobatics training=trained]]   a skill's actions, as pf2e_skills lists them
    #   [[pf2list kind=item tradition=weapon-rune]]                 the weapon runes (or armor-rune, shield-rune)
    #   [[pf2list kind=item tradition=specific-weapon]]             the specific weapons, staves aside (or base-weapon,
    #                                                               base-armor, specific-armor)
    #   [[pf2list kind=item tradition=magical-ammunition]]          the magical ammunition
    #   [[pf2list kind=item tradition=worn]]                        the magic items worn (or held)
    #   [[pf2list kind=item tradition=mundane-assistive]]           the mundane assistive items (or assistive-spend, the
    #                                                               items only the Magical Assistive Items RPP spend gives)
    #   [[pf2list kind=item trait=injury exclude="A; B"]]           every match but those named, split by semicolons
    #   [[pf2list kind=item tradition=consumable excludecategory="potion; snare"]]
    #                                                               every match but those with any of these traits or tags
    #   [[pf2compendium kind=spell tradition=arcane text="..."]]    a link to the compendium with those filters
    #
    # Each is a wiki markdown extension (`regex` and `parse`), run after the Markdown, so the HTML it gives is kept as
    # it is. A mistake in a tag shows on the page as a box, so it gets noticed and fixed.
    module WikiTags

      KINDS = %w{spell feat item action condition minion}.freeze

      NOUNS = { 'spell' => 'spells', 'feat' => 'feats', 'item' => 'items', 'action' => 'actions',
                'condition' => 'conditions', 'minion' => 'minions' }.freeze

      # The filters a pf2list tag takes, besides kind and style. `tradition` is each kind's tag, as in the compendium.
      # `skill` takes feats, by their `assoc_skill`, and actions, by the skill's `actions` in pf2e_skills.
      # `training` (untrained or trained) takes actions only. `exclude` names entries to leave out, split by
      # semicolons, as some names have commas. `excludecategory` names traits or tags (an item's category, such as
      # snare or magical-ammunition), split the same way, and leaves out every entry with any of them.
      LIST_FILTERS = %w{tradition rank level trait rarity action skill training exclude excludecategory}.freeze

      # The kinds the skill filters take.
      SKILL_KINDS = { 'skill' => %w{feat action}, 'training' => %w{action} }.freeze

      TRAININGS = %w{untrained trained}.freeze

      # The filters a pf2compendium tag passes on, as the compendium's query string names them.
      COMPENDIUM_FILTERS = %w{kind q lmin lmax trait tradition action rarity}.freeze

      # `key=value` pairs. A value runs to the next ` key=`, or is written in quotes. The wiki has already turned
      # some characters into entities (an apostrophe, a quote), so they're turned back.
      def self.args(text)
        text = CGI.unescapeHTML(text.to_s)

        text.scan(/(\w+)=(?:"([^"]*)"|(.*?))(?=\s+\w+=|\s*\z)/).to_h do |key, quoted, plain|
          [ key.downcase, (quoted || plain).to_s.strip ]
        end
      end

      def self.error(key, args = {}, inline: false)
        tag = inline ? 'span' : 'div'

        "<#{tag} class=\"alert alert-danger pf2-wiki-error\">#{CGI.escapeHTML(t(key, **args))}</#{tag}>"
      end

      # The kind and name a pf2 or pf2link tag names, or nil.
      def self.named(args)
        kind = KINDS.find { |one| args.key?(one) }

        kind ? [ kind, args[kind] ] : nil
      end

      # The card for a pf2 or pf2link tag, or the box saying why there isn't one.
      def self.card_or_error(args, tag, inline: false)
        kind, name = named(args)
        return [ nil, error('pf2e.wiki_no_name', { :tag => tag }, inline: inline) ] unless kind && !name.to_s.empty?

        card = Lookup.card(kind, name)

        if card[:renamed_to]
          return [ nil, error('pf2e.wiki_renamed', { :old => card[:old], :new => card[:name] }, inline: inline) ]
        end

        return [ nil, error('pf2e.wiki_missing', { :kind => kind, :name => name }, inline: inline) ] if card[:missing]

        [ card, nil ]
      end

      # "3", "1-3", or "cantrip" to a range, or nil when it isn't one. Cantrips are listed at 0, before rank 1.
      def self.range(text)
        case text.to_s.strip
        when /\Acantrips?\z/i then (0..0)
        when /\A(\d+)\z/ then ($1.to_i..$1.to_i)
        when /\A(\d+)\s*-\s*(\d+)\z/ then ($1.to_i..$2.to_i)
        end
      end

      # A range like "1-3" includes each cost inside it, and a choice like "1/2" each of its two.
      def self.cost_matches?(code, wanted)
        return false if code.nil?

        span = code.match(/\A(\d)[-\/](\d)\z/)
        return wanted.to_i.between?(span[1].to_i, span[2].to_i) if span && wanted =~ /\A\d\z/

        code == wanted
      end

      # Whether a feat's `assoc_skill`, one skill or a list of them, includes the skill wanted.
      def self.skill_matches?(name, wanted)
        Array(Lookup.entry('feat', name)&.dig('assoc_skill')).any? { |skill| skill.to_s.downcase == wanted }
      end

      # The actions pf2e_skills lists for a skill, or for every skill when none is given, at one training
      # (untrained or trained), or at both when none is given.
      def self.skill_actions(skill, training)
        (Global.read_config('pf2e_skills') || {}).each_with_object([]) do |(name, details), out|
          next if skill && name.to_s.downcase != skill
          actions = details.is_a?(Hash) ? details['actions'] : nil
          next unless actions.is_a?(Hash)

          actions.each { |level, names| out.concat(Array(names)) if training.nil? || level.to_s.downcase == training }
        end
      end

      # The names an `exclude` filter gives, split by semicolons.
      def self.excluded(text)
        text.to_s.split(';').map(&:strip).reject(&:empty?)
      end

      # An index row's traits and tags together, as an `excludecategory` filter reads them.
      def self.categories_of(row)
        Array(row[5]) + Array(row[6])
      end

      # Every trait and tag a kind's entries have, so a misspelled `excludecategory` name can be caught.
      def self.kind_categories(kind)
        Lookup.index['rows'].select { |row| row[0] == kind }.flat_map { |row| categories_of(row) }.uniq
      end

      # The index rows a pf2list tag's filters match, by level and then name.
      def self.list_rows(kind, filters)
        levels = range(filters['rank'] || filters['level'])
        skill, training = filters['skill']&.downcase, filters['training']&.downcase
        listed = kind == 'action' && (skill || training) ? skill_actions(skill, training) : nil

        rows = Lookup.index['rows'].select do |row|
          next false unless row[0] == kind
          next false if levels && !(row[2] && levels.include?(row[2]))
          next false if filters['tradition'] && !Array(row[6]).include?(filters['tradition'].downcase)
          next false if filters['trait'] && !Array(row[5]).include?(filters['trait'].downcase)
          next false if filters['rarity'] && row[4] != filters['rarity'].downcase
          next false if filters['action'] && !cost_matches?(row[3], filters['action'].downcase)
          next false if listed && !listed.include?(row[1])
          next false if kind == 'feat' && skill && !skill_matches?(row[1], skill)

          true
        end

        # Cantrips, all at 0, go by their own rank, which only a cantrip's row carries.
        rows.sort_by { |row| [ row[2] || 0, row[7] || 0, row[1].downcase ] }
      end

      # A condition has no level, action cost, or traits, so its table is its names alone. An action has no level,
      # and a minion neither a level nor an action cost. A cantrip's rank shows as "Cantrip 3", and traits are
      # capitalized as cards show them.
      def self.list_table(kind, rows)
        level = kind == 'spell' ? 'Rank' : 'Level'
        levels = ![ 'action', 'condition', 'minion' ].include?(kind)
        costs = ![ 'condition', 'minion' ].include?(kind)
        traits = kind != 'condition'

        body = rows.map do |row|
          cells = [ "<td>#{Lookup.link(kind, row[1])}</td>" ]
          cells << "<td>#{kind == 'spell' && row[2] == 0 ? "Cantrip #{row[7] || 1}" : row[2]}</td>" if levels
          cells << "<td>#{Lookup::Html.code_icons(row[3])}</td>" if costs
          cells << "<td>#{CGI.escapeHTML(Array(row[5]).map { |one| Lookup.trait_name(one) }.join(', '))}</td>" if traits
          "<tr>#{cells.join}</tr>"
        end

        head = [ '<th>Name</th>', levels ? "<th>#{level}</th>" : nil, costs ? '<th>Actions</th>' : nil,
                 traits ? '<th>Traits</th>' : nil ].compact.join

        "<table class=\"pf2-table pf2-wiki-list\"><thead><tr>#{head}</tr></thead><tbody>#{body.join}</tbody></table>"
      end
    end

    # [[pf2 spell=Fireball]]: the full card. On a line of its own it takes the paragraph around it.
    class WikiCardTag
      def self.regex
        /(<p>)?\[\[pf2 ([^\]]*)\]\](?(1)<\/p>)/i
      end

      def self.parse(matches)
        card, error = WikiTags.card_or_error(WikiTags.args(matches[2]), 'pf2')

        error || Lookup::Html.card(card)
      end
    end

    # [[pf2link spell=Haste]]: a link the portal opens as a card in the page. Its address is the card's own page, so it
    # works in a new tab too.
    class WikiLinkTag
      def self.regex
        /\[\[pf2link ([^\]]*)\]\]/i
      end

      def self.parse(matches)
        args = WikiTags.args(matches[1])
        card, error = WikiTags.card_or_error(args, 'pf2link', inline: true)
        return error if error

        Lookup.link(card[:kind], card[:name], args['text'].to_s.empty? ? WikiTags.named(args).last : args['text'])
      end
    end

    # [[pf2list kind=spell tradition=arcane rank=3]]: every match, as a table of links, or as full cards with
    # style=cards.
    class WikiListTag
      def self.regex
        /(<p>)?\[\[pf2list ([^\]]*)\]\](?(1)<\/p>)/i
      end

      def self.parse(matches)
        args = WikiTags.args(matches[2])
        kind = args['kind'].to_s.downcase

        return WikiTags.error('pf2e.wiki_bad_kind', { :kind => args['kind'].to_s }) unless WikiTags::KINDS.include?(kind)

        unknown = args.keys - [ 'kind', 'style' ] - WikiTags::LIST_FILTERS
        unknown += WikiTags::SKILL_KINDS.select { |filter, kinds| args.key?(filter) && !kinds.include?(kind) }.keys
        return WikiTags.error('pf2e.wiki_bad_filter', { :tag => 'pf2list', :filter => unknown.first }) if unknown.any?

        if args['training'] && !WikiTags::TRAININGS.include?(args['training'].downcase)
          return WikiTags.error('pf2e.wiki_bad_training', { :training => args['training'] })
        end

        style = args['style'].to_s.downcase
        return WikiTags.error('pf2e.wiki_bad_style', { :style => args['style'] }) unless [ '', 'cards', 'table' ].include?(style)

        if args['rank'] || args['level']
          wanted = args['rank'] || args['level']
          return WikiTags.error('pf2e.wiki_bad_level', { :level => wanted }) unless WikiTags.range(wanted)
        end

        rows = WikiTags.list_rows(kind, args.reject { |_key, value| value.to_s.empty? })

        # A name the list doesn't have shows a box, so a misspelled one can't leave its entry on the page.
        excluded = WikiTags.excluded(args['exclude'])
        listed = rows.map { |row| row[1].downcase }
        stray = excluded.find { |name| !listed.include?(name.downcase) }
        return WikiTags.error('pf2e.wiki_bad_exclude', { :name => stray }) if stray

        excluded = excluded.map(&:downcase)
        rows = rows.reject { |row| excluded.include?(row[1].downcase) }

        # A category no entry of the kind has shows a box too. It's checked against the whole kind, not this list, so
        # leaving out a category this list's levels happen not to have isn't a mistake.
        categories = WikiTags.excluded(args['excludecategory']).map(&:downcase)
        known = WikiTags.kind_categories(kind)
        stray = categories.find { |name| !known.include?(name) }
        return WikiTags.error('pf2e.wiki_bad_exclude_category', { :name => stray, :kinds => WikiTags::NOUNS[kind] }) if stray

        rows = rows.reject { |row| (WikiTags.categories_of(row) & categories).any? }

        return "<p>#{CGI.escapeHTML(t('pf2e.wiki_list_none', :kinds => WikiTags::NOUNS[kind]))}</p>" if rows.empty?

        if style == 'cards'
          "<div class=\"pf2-wiki-cards\">#{rows.map { |row| Lookup::Html.card(Lookup.card(kind, row[1])) }.join}</div>"
        else
          WikiTags.list_table(kind, rows)
        end
      end
    end

    # [[pf2compendium kind=spell tradition=arcane text="arcane spells in the Pathfinder Compendium"]]: a link to the
    # compendium with those filters.
    class WikiCompendiumTag
      def self.regex
        /\[\[pf2compendium ?([^\]]*)\]\]/i
      end

      def self.parse(matches)
        args = WikiTags.args(matches[1])

        unknown = args.keys - [ 'text' ] - WikiTags::COMPENDIUM_FILTERS
        return WikiTags.error('pf2e.wiki_bad_filter', { :tag => 'pf2compendium', :filter => unknown.first }, inline: true) if unknown.any?

        filters = args.slice(*WikiTags::COMPENDIUM_FILTERS).transform_values { |value| value.downcase }
        filters['q'] = args['q'] if args['q']
        text = args['text'].to_s.empty? ? t('pf2e.wiki_compendium_link') : args['text']

        "<a href=\"#{CGI.escapeHTML(Lookup::Html.compendium_url(filters))}\">#{CGI.escapeHTML(text)}</a>"
      end
    end

    module WikiTags
      # The tags the wiki runs. Each regex needs its own tag name followed by a space, so their order doesn't matter.
      EXTENSIONS = [ WikiCardTag, WikiLinkTag, WikiListTag, WikiCompendiumTag ].freeze
    end
  end
end
