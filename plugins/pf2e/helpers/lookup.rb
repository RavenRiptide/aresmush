require 'digest'
require 'cgi'

module AresMUSH
  module Pf2e

    # The Pathfinder Compendium: a card for every spell, feat, item, action, condition and minion, built from the tables the
    # game plays by. The profile sheet, the compendium page, search and wiki tags all draw these cards.
    #
    # Two answers:
    #
    # - `index`: one compact row per entry, `[kind, name, level, action_code, rarity, [traits], [tags]]`
    #   (a cantrip's row adds its own rank at the end, as its level is 0), and a `version` that changes whenever a row does. Built once per config load and kept until the
    #   config reloads (`clear!`, from `LookupConfigHandler`).
    # - `card(kind, name)`: one card hash, worked out when asked. A card reads config only.
    #
    # The builders contain no rules. They read fields and format them.
    module Lookup

      KINDS = %w{spell feat item action condition minion}.freeze

      RARITIES = %w{uncommon rare unique}.freeze

      # Old names come from these sections of `pf2e_renames`, for every kind.
      RENAME_SECTIONS = %w{spells feats items}.freeze

      @lock = Mutex.new
      @built = nil

      # Each kind's builder. A method, because the builders are defined in files loaded after this one.
      def self.builders
        {
          'spell' => SpellCard,
          'feat' => FeatCard,
          'item' => ItemCard,
          'action' => ActionCard,
          'condition' => ConditionCard,
          'minion' => MinionCard
        }
      end

      # { 'version' => ..., 'rows' => [...] }
      def self.index
        built[:index]
      end

      def self.version
        index['version']
      end

      def self.clear!
        @lock.synchronize { @built = nil }
      end

      def self.built
        @lock.synchronize { @built ||= build }
      end

      def self.build
        rows = []
        entries = {}
        names = {}

        KINDS.each do |kind|
          builder = builders[kind]
          found = builder.entries

          entries[kind] = found
          names[kind] = found.keys.to_h { |name| [ name.downcase, name ] }
          found.sort_by { |name, _| name.downcase }.each { |name, details| rows << builder.row(name, details) }
        end

        version = Digest::SHA1.hexdigest(rows.to_json)[0, 12]

        { :index => { 'version' => version, 'rows' => rows }, :entries => entries, :names => names }
      end

      # One entry's config, by the name as the game spells it, or nil.
      def self.entry(kind, name)
        (built[:entries][kind.to_s] || {})[name]
      end

      # Every name a kind has, as the game spells it.
      def self.names_of(kind)
        (built[:names][kind.to_s] || {}).values
      end

      # The name as the game spells it, or nil.
      def self.canonical(kind, name)
        (built[:names][kind.to_s] || {})[name.to_s.strip.downcase]
      end

      def self.key(kind, name)
        "#{kind}:#{name}"
      end

      # "spell:Fireball" to [ 'spell', 'Fireball' ].
      def self.parse_key(key)
        kind, name = key.to_s.split(':', 2)

        [ kind.to_s.strip.downcase, name.to_s.strip ]
      end

      # One card, or why there isn't one: `{ key, missing: true }`, or `{ key, renamed_to }` for an old name
      # whose new one the game has.
      def self.card(kind, name)
        kind = kind.to_s.downcase
        key = key(kind, name)

        return missing(key, name) unless builders[kind]

        found = canonical(kind, name)

        if found
          return builders[kind].card(found, built[:entries][kind][found])
        end

        extra = builders[kind].respond_to?(:card_by_pattern) ? builders[kind].card_by_pattern(name) : nil
        return extra if extra

        renamed(kind, key, name) || missing(key, name)
      end

      def self.card_for_key(key)
        kind, name = parse_key(key)

        card(kind, name)
      end

      def self.missing(key, name)
        { :key => key, :missing => true, :message => t('pf2e.lookup_missing', :name => name) }
      end

      def self.renamed(kind, key, name)
        RENAME_SECTIONS.each do |section|
          found = Renames.lookup(name, Renames.table(section))
          next unless found

          old, row = found
          to = row['to']
          canonical_to = to && canonical(kind, to)
          next unless canonical_to

          return { :key => key, :renamed_to => key(kind, canonical_to), :name => canonical_to, :old => old,
                   :message => t('pf2e.lookup_renamed', :old => old, :new => canonical_to) }
        end

        nil
      end

      # A card hash. `links` lists every card the card's text links to, so the portal can ask for them early.
      def self.card_hash(kind, name, label: '', actions: nil, rarity: 'common', traits: [], stats: [], body: '', after: '')
        stats = stats.reject { |_label, html| html.nil? || html.to_s.empty? }
        html = ([ body, after ] + stats.map(&:last)).join(' ')

        {
          :key => key(kind, name),
          :kind => kind,
          :name => name,
          :label => label.to_s,
          :actions => actions.to_s,
          :rarity => rarity,
          :traits => traits,
          :stats => stats,
          :body => body.to_s,
          :after => after.to_s,
          :links => html.scan(/data-pf2-key="([^"]+)"/).flatten.map { |one| CGI.unescapeHTML(one) }.uniq
        }
      end

      # ------------------------------------------------------------------------------
      # Formatting shared by the builders

      # A link to another card, or the plain text when the game has no such entry.
      def self.link(kind, name, text = nil)
        text = (text || name).to_s
        found = canonical(kind, name)

        return CGI.escapeHTML(text) unless found

        key = CGI.escapeHTML(key(kind, found))
        href = "/pf2/compendium/#{kind}/#{CGI.escape(found).gsub('+', '%20')}"

        "<a class=\"pf2-card-link\" href=\"#{href}\" data-pf2-key=\"#{key}\">#{CGI.escapeHTML(text)}</a>"
      end

      # The rarity a row carries: its own `rarity` field, a rarity trait, or `uncommon: true`.
      def self.rarity(details)
        own = details['rarity'].to_s.downcase
        return own if RARITIES.include?(own)

        trait = Array(details['traits']).map { |one| one.to_s.downcase }.find { |one| RARITIES.include?(one) }
        return trait if trait

        details['uncommon'] ? 'uncommon' : 'common'
      end

      # Traits without the rarity, lowercase, for the index's filters.
      def self.trait_keys(details)
        Array(details['traits']).map { |one| one.to_s.downcase }.reject { |one| RARITIES.include?(one) }.uniq
      end

      # Traits without the rarity, as a card shows them.
      def self.trait_names(details)
        Array(details['traits']).reject { |one| RARITIES.include?(one.to_s.downcase) }
                                .map { |one| trait_name(one) }.uniq
      end

      # "two-hand-d10" to "Two-Hand-d10"; a trait already written with capitals stays as it is.
      def self.trait_name(trait)
        trait = trait.to_s
        return trait if trait =~ /[A-Z]/

        trait.split(' ').map do |word|
          word.split('-').map { |part| part =~ /\A\d*d\d+\z/ ? part : part.capitalize }.join('-')
        end.join(' ')
      end

      # The action cost in a field, as the index's code: 1, 2, 3, r, f, a range like "1-3", a choice like "1/2",
      # or "long".
      def self.action_code(value)
        text = value.to_s.strip.downcase

        case text
        when '' then nil
        when '1', '2', '3' then text
        when 'reaction' then 'r'
        when 'free' then 'f'
        when /\A(\d) to (\d)\z/ then "#{$1}-#{$2}"
        when /\A(\d) or (\d)\z/ then "#{$1}/#{$2}"
        when /minute|hour|day/ then 'long'
        else nil
        end
      end

      # The icon beside a card's name: one action, two, three, a reaction or a free action. Any other cost is a
      # Cast line (`cast_html`), as Archives of Nethys shows it.
      def self.actions_html(value)
        code = action_code(value)

        code && code.size == 1 ? Text.icon(code) : ''
      end

      # A cost that isn't a single icon, for the Cast line: "[1] to [3]", "[1] or [2]", or a time in words. Nothing
      # for a cost the icon beside the name shows.
      def self.cast_html(value)
        text = value.to_s.strip
        return '' if text.empty? || !actions_html(text).empty?

        if text =~ /\A(\d) (to|or) (\d)\z/i
          return "#{Text.icon($1)} #{$2.downcase} #{Text.icon($3)}"
        end

        CGI.escapeHTML(text)
      end

      # Copper to "1,500 gp, 5 sp". Nothing for an item with no price.
      def self.price(copper)
        copper = copper.to_i
        return nil if copper <= 0

        gp, rest = copper.divmod(100)
        sp, cp = rest.divmod(10)

        parts = []
        parts << "#{gp.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} gp" if gp.positive?
        parts << "#{sp} sp" if sp.positive?
        parts << "#{cp} cp" if cp.positive?
        parts.join(', ')
      end

      # 0.1 Bulk is "L", none is "—".
      def self.bulk(value)
        return nil if value.nil?

        number = value.to_f
        return '—' if number.zero?
        return 'L' if number < 1

        number == number.floor ? number.to_i.to_s : number.to_s
      end

      def self.signed(value)
        number = value.to_i

        number.negative? ? "−#{number.abs}" : "+#{number}"
      end

      def self.ordinal(number)
        number = number.to_i
        suffix = (11..13).include?(number % 100) ? 'th' : { 1 => 'st', 2 => 'nd', 3 => 'rd' }.fetch(number % 10, 'th')

        "#{number}#{suffix}"
      end

      # A `{ max, per }` frequency, `per` being "day" or an ISO 8601 span such as "PT10M", in words.
      def self.frequency(value)
        return value.to_s if !value.is_a?(Hash)

        times = { 1 => 'once', 2 => 'twice' }.fetch(value['max'].to_i, "#{value['max']} times")
        per = value['per'].to_s

        if per =~ /\APT?(\d+)([HMSD])\z/i
          count = $1.to_i
          unit = { 'H' => 'hour', 'M' => 'minute', 'S' => 'second', 'D' => 'day' }[$2.upcase]
          return count == 1 ? "#{times} per #{unit}" : "#{times} every #{count} #{unit}s"
        end

        "#{times} per #{per.tr('_', ' ')}"
      end

      # A list of spell names as links, joined.
      def self.spell_links(names)
        Array(names).map { |name| link('spell', name, name.to_s.downcase) }.join(', ')
      end
    end
  end
end
