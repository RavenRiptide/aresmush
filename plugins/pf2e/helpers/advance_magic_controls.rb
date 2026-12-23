module AresMUSH
  module Pf2e

    # The spell picks the Level Advancement tab offers: each spellbook or repertoire the level adds to (the class's
    # own, and each archetype's), the signature spells to choose, the innate spells to choose, and the one spell a
    # spontaneous caster may swap. Each list's spells come page by page from `AdvanceOptions`, asked of the rule
    # `advance/spell` and `advance/swapspell` run (`AdvanceSpellPicks`), so the tab never offers a spell the game
    # would refuse.
    module AdvanceMagicControls

      WORDS = %w(pf2e.advance_web_spells_repertoire pf2e.advance_web_spells_spellbook pf2e.advance_web_spells_familiar
                 pf2e.advance_web_spells_archetype pf2e.advance_web_spells_any_rank pf2e.advance_web_spells_new_rank
                 pf2e.advance_web_signature_line pf2e.advance_web_signature_label pf2e.advance_web_swap_line
                 pf2e.advance_web_swap_option).freeze

      # Each spellbook or repertoire with a pick still open, from `[ source, slots ]` pairs in the order
      # `Advancement::Outstanding` lists them, with the lines it gave for them.
      def self.lists(char, type, lines)
        sources(char, type).zip(lines).map { |(source, slots), line| list(char, type, source, slots, line) }
      end

      # `[ source, rank => picks ]` for each source with a pick open. A list keyed by rank alone is the class's own.
      def self.sources(char, type)
        pools(char, type).select { |_source, slots| Advancement::Outstanding.open_leaf?(slots) }
      end

      # `[ source, rank => picks ]` for each source the level adds to, open or not.
      def self.pools(char, type)
        pool = (char.pf2_to_assign || {})[type]
        return [] unless pool.is_a?(Hash)

        charclass = (char.pf2_base_info || {})['charclass'].to_s
        keyed = pool.keys.any? { |key| !Pf2e.level_key?(key) }

        (keyed ? pool.select { |_source, slots| slots.is_a?(Hash) } : { charclass => pool }).to_a
      end

      # Each repertoire and spellbook holding a spell the level chose, by source, whether or not it still owes a pick,
      # for Your Choices So Far. Each spell is the row What's Left sends, so its Replace opens the same list.
      def self.chosen_lists(char)
        charclass = (char.pf2_base_info || {})['charclass'].to_s

        %w(repertoire spellbook).flat_map do |type|
          pools(char, type).filter_map do |source, slots|
            ranked = slots.select { |rank, _picks| ChargenOptions.spell_rank(rank) == rank.to_s }
            spells = ranked.keys.sort_by { |rank| ChargenView.rank_order(rank) }
                           .flat_map { |rank| ChargenControls.picked(ranked[rank]).map { |spell| chosen(type, source, rank, spell) } }
            next if spells.empty?

            familiar = type == 'spellbook' && source.casecmp?(charclass) && ChargenControls.familiar_spellbook?(char)
            _heading, title, = ChargenControls::SPELL_LIST_WORDS[familiar ? 'familiar' : type]

            { type: type, class: source, list: "#{type}:#{source}", title: title, spells: spells }
          end
        end
      end

      def self.list(char, type, source, slots, line)
        charclass = (char.pf2_base_info || {})['charclass'].to_s
        own = source.casecmp?(charclass)
        familiar = type == 'spellbook' && own && ChargenControls.familiar_spellbook?(char)
        heading, title, = ChargenControls::SPELL_LIST_WORDS[familiar ? 'familiar' : type]
        ranked = slots.select { |rank, _picks| ChargenOptions.spell_rank(rank) == rank.to_s }

        { action: 'advance_spell', type: type, class: source, line: line, heading: heading, title: title,
          hint: list_line(type, ranked, :familiar => familiar, :archetype => own ? nil : source),
          new_rank: own ? new_rank(char, charclass) : nil,
          open: open_ranks(type, source, ranked) + any_ranks(char, type, source, slots),
          spells: ranked.keys.sort_by { |rank| ChargenView.rank_order(rank) }
                        .flat_map { |rank| ChargenControls.picked(ranked[rank]).map { |spell| chosen(type, source, rank, spell) } } }
      end

      def self.open_ranks(type, source, ranked)
        ranked.keys.sort_by { |rank| ChargenView.rank_order(rank) }.filter_map do |rank|
          count = open_count(ranked[rank])
          next if count.zero?

          { rank: rank, element: element(type, source, rank), heading: ChargenControls.spell_heading(rank), count: count,
            line: ChargenControls.spells_left(rank, count) }
        end
      end

      # A slot of any rank, which a spell of any rank the character can cast fills.
      def self.any_ranks(char, type, source, slots)
        slots.select { |key, _picks| Pf2emagic.any_rank?(key) }.filter_map do |key, picks|
          count = open_count(picks)
          next if count.zero?

          top = [ Pf2e.preview_max_spell_rank(char, source), Pf2emagic.any_rank_cap(key) ].compact.min.to_i
          { rank: 'any', element: element(type, source, 'any'), heading: 'Choose a Spell', count: count, line: any_rank_line(count, top) }
        end
      end

      # A spell this level chose, with the list a pick replacing it opens.
      def self.chosen(type, source, rank, spell)
        ChargenControls.spell_row(type, rank, spell).merge(element: element(type, source, rank))
      end

      def self.element(type, source, rank)
        "spell:#{type}:#{source}:#{rank}"
      end

      def self.open_count(picks)
        Array(picks).count { |pick| pick.to_s.casecmp?('open') }
      end

      # "Choose 2 1st-rank spells to add to your repertoire.": every pick at each rank, chosen or not.
      def self.list_line(type, ranked, familiar: false, archetype: nil)
        return nil if ranked.empty?

        counts = ChargenControls.spell_counts(ranked)
        return t('pf2e.advance_web_spells_archetype', :counts => counts, :archetype => archetype, :list => type) if archetype
        return t('pf2e.advance_web_spells_familiar', :counts => counts) if familiar

        t("pf2e.advance_web_spells_#{type}", :counts => counts)
      end

      def self.any_rank_line(count, rank)
        t('pf2e.advance_web_spells_any_rank', :count => count, :rank => Pf2emagic.ordinal_level(rank.to_i))
      end

      # The sentence for a level that reaches a new rank of spells, or nil.
      def self.new_rank(char, charclass)
        after = Pf2e.preview_max_spell_rank(char, charclass)
        held = char.magic && char.magic.spells_per_day[charclass]
        before = (held.is_a?(Hash) ? held.keys : []).reject { |rank| rank.to_s.casecmp?('cantrip') }.map(&:to_i).max

        after && (before.nil? || after > before) ? new_rank_line(DraftSheet.of(char).level, after) : nil
      end

      def self.new_rank_line(level, rank)
        t('pf2e.advance_web_spells_new_rank', :level => level, :rank => rank_words(rank))
      end

      # "1st-rank"
      def self.rank_words(rank)
        ChargenControls.rank_words(rank)
      end

      # ------------------------------------------------------------------------------
      # Signature spells
      # ------------------------------------------------------------------------------

      # The level's signature spells, each rank's to choose from the spells the repertoire holds at that rank.
      def self.signatures(char, lines)
        open = sources(char, 'signature').flat_map do |source, slots|
          slots.keys.sort_by { |rank| ChargenView.rank_order(rank) }.filter_map do |rank|
            next if open_count(slots[rank]).zero?

            found = AdvanceSpellPicks.candidates(char, 'type' => 'signature', 'class' => source, 'rank' => rank)
            { rank: rank, class: source, label: signature_label(rank), element: element('signature', source, rank),
              count: open_count(slots[rank]), options: found.is_a?(Err) ? [] : found.map { |row| row['name'] } }
          end
        end

        [ { action: 'advance_spell', type: 'signature', line: lines.first, heading: 'Signature Spells',
            hint: t('pf2e.advance_web_signature_line'), open: open } ]
      end

      def self.signature_label(rank)
        t('pf2e.advance_web_signature_label', :rank => rank_words(rank))
      end

      # ------------------------------------------------------------------------------
      # Innate spells
      # ------------------------------------------------------------------------------

      # The innate spells the level grants that are still to choose, by rank.
      def self.innate(char, lines)
        open = sources(char, 'innate').flat_map do |source, slots|
          slots.keys.sort_by { |rank| ChargenView.rank_order(rank) }.filter_map do |rank|
            count = open_count(slots[rank])
            next if count.zero?

            { rank: rank, class: source, element: element('innate', source, rank), heading: 'Choose an Innate Spell', count: count,
              line: ChargenControls.spells_left(rank, count) }
          end
        end

        [ { action: 'advance_spell', type: 'innate', line: lines.first, heading: 'Innate Spells', open: open } ]
      end

      # ------------------------------------------------------------------------------
      # The swap
      # ------------------------------------------------------------------------------

      # The one spell a spontaneous caster may swap each level, which they needn't: the repertoire's spells to
      # swap out, each opening the list of its replacements. Nil for anyone else, and once the swap is made.
      def self.swap(char)
        magic = char.magic
        charclass = (char.pf2_base_info || {})['charclass']
        return nil unless magic && char.advancing && Pf2emagic.get_caster_type(charclass) == 'spontaneous'
        return nil if (char.pf2_advancement || {})['repertoire_swap']

        locked = AdvanceSpellPicks.locked_spells(char).map { |spell| spell.to_s.downcase }
        held = (magic.repertoire || {})[charclass] || {}

        options = held.keys.sort_by { |rank| ChargenView.rank_order(rank) }.flat_map do |rank|
          ChargenControls.picked(held[rank]).reject { |spell| locked.include?(spell.downcase) }
            .map { |spell| { value: spell, rank: rank, label: swap_option(spell, rank), element: "swap:#{rank}" } }
        end
        return nil if options.empty?

        { heading: 'Swapping a Spell', line: t('pf2e.advance_web_swap_line'), label: 'Spell to swap out', options: options,
          replace_heading: 'Choose a Replacement' }
      end

      # "Fear (1st rank)"
      def self.swap_option(spell, rank)
        words = Pf2emagic::SpellPick.cantrip?(rank) ? 'cantrip' : "#{Pf2emagic.ordinal_level(rank.to_i)} rank"

        t('pf2e.advance_web_swap_option', :spell => spell, :rank => words)
      end
    end
  end
end
