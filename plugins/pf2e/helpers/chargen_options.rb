module AresMUSH
  module Pf2e

    # One list of candidates for the chargen tab's step 4, filtered and paged here: the feats a slot could take
    # (`feat:<type>`), the options a feat or class choice offers (`choice:<name>`), or the spells a spell pick
    # could name (`spell:<list>:<rank>`). Each row is
    # `{ name, key, available, reason }`, where `key` opens the option's compendium card and `reason` says why
    # an unavailable one can't be selected yet. A choice's rows also have `text` and `facts`, what an option without
    # a card offers: `facts` are `{ label, value }`, each on a line of its own.
    #
    # A list holds what the game offers and nothing more. A feat for another ancestry or class, above the
    # character's level, or needing another heritage, subclass, or deity is left out rather than shown as
    # unavailable, and so is a companion type nothing gives access to (the Riding Drake). Whether a feat can be selected is asked once per candidate per request, only
    # for the candidates the filter leaves.
    module ChargenOptions

      PAGE = 20

      # The gates that mean the game never offers a feat to this character, as opposed to not yet.
      NEVER = %w(details lineage charclass ancestry).freeze

      # Prerequisites only Basic Information settles: heritage, subclass, deity, alignment, sanctification, and
      # the class's Hit Points. A feat failing one of these is left out like a feat for another ancestry, since
      # nothing on step 4 or after it can meet it.
      FIXED_PREREQS = %w(heritage orheritage specialize ordeity oralign sanctification max_class_hp).freeze

      # The feat lists step 4 has slots for.
      FEAT_LISTS = %w(ancestry charclass skill general).freeze

      # The spell lists step 4 has: a class's spellbook or repertoire, an innate spell, and a makeshift staff.
      SPELL_LISTS = %w(spellbook repertoire innate makeshift).freeze

      # `{ element:, rows:, page:, more:, total: }`, or an Err for a list the tab doesn't have. `replace` is the
      # spell a spell list's pick would take the place of.
      def self.of(char, element, filter = '', page = 1, all = false, replace = nil)
        kind, name = element.to_s.split(':', 2)

        rows = case kind
               when 'feat' then FEAT_LISTS.include?(name.to_s) ? feat_rows(char, name, filter, all) : nil
               when 'choice' then choice_rows(char, name.to_s, filter)
               when 'spell' then spell_rows(char, name.to_s, filter, replace.presence)
               end

        return Err.new(:no_such_list, 'pf2e.cg_web_no_such_list') unless rows

        page_of(element, rows, page)
      end

      # One page of a list, working out only the rows it shows.
      def self.page_of(element, rows, page)
        page = [ page.to_i, 1 ].max
        shown = rows.slice((page - 1) * PAGE, PAGE) || []

        { element: element, rows: shown.map { |row| row.respond_to?(:call) ? row.call : row }, page: page,
          more: rows.size > page * PAGE, total: rows.size }
      end

      def self.matches?(filter, name, traits = [])
        text = filter.to_s.strip.downcase
        return true if text.empty?

        name.to_s.downcase.include?(text) || Array(traits).any? { |trait| trait.to_s.downcase == text }
      end

      # ------------------------------------------------------------------------------
      # Feats
      # ------------------------------------------------------------------------------

      # A row for each feat of the type the character could ever be offered at their level, sorted by name.
      # Rows are lambdas, so a feat's reason and the skills it would reopen are worked out only for the page
      # shown.
      #
      # The Level Advancement tab narrows and words its lists with the rest: `only` answers whether a feat belongs
      # in the list, given its name and details; `unsaid` names gates the tab explains in a note of its own, so a
      # row gives only its other reasons; and `words` gives the locale key for a note the tab words differently.
      def self.feat_rows(char, type, filter, all, only: nil, unsaid: [], words: {})
        level = Pf2e.effective_char_level(char)
        tally = Pf2e.feat_tally(char)
        wanted = type.capitalize

        (Global.read_config('pf2e_feats') || {}).sort.filter_map do |name, details|
          next unless details.is_a?(Hash) && Array(details['feat_type']).include?(wanted)
          next if (details['prereq'] || {})['level'].to_i > level
          next unless matches?(filter, name, details['traits'])
          next if only && !only.call(name, details)
          next if Pf2e.feat_repeat_block(char, name, details, tally[name.to_s.upcase], level)

          blocks = Pf2e.feat_blocks(char, name, details)
          next if (blocks & NEVER).any?
          next if !all && blocks.any?
          next if blocks.include?('prerequisites') && fixed_prereq_unmet?(char, details['prereq'], level)

          lambda { feat_row(char, name, details, blocks, :unsaid => unsaid, :words => words) }
        end
      end

      # Whether the feat asks for something only Basic Information settles that the character doesn't have.
      def self.fixed_prereq_unmet?(char, prereq, level)
        (prereq || {}).slice(*FIXED_PREREQS).any? { |key, value| !Pf2e.meets_prereqs?(char, { key => value }, level) }
      end

      def self.feat_row(char, name, details, blocks, unsaid: [], words: {})
        reopens = reopened_skills(char, details)
        note = words.fetch(:reopens, 'pf2e.cg_web_feat_reopens')

        { name: name, key: "feat:#{name}", available: blocks.empty?, reason: feat_reason(char, name, details, blocks - unsaid),
          reopens: reopens, note: reopens.empty? ? nil : t(note, :skills => reopens.to_sentence) }
      end

      # Why a feat can't be selected yet: the game's own explanation where it has one, else its prerequisites.
      def self.feat_reason(char, name, details, blocks)
        return nil if blocks.empty?

        explained = Pf2e.explain_feat_block(char, details, name)
        return ChargenView.plain(explained) if explained

        needs = blocks.include?('prerequisites') ? Pf2e.prereq_lines(details['prereq'], details['assoc_charclass']).map(&:last) : []

        needs.empty? ? t('pf2e.cg_web_feat_unmet') : t('pf2e.cg_web_feat_needs', :needs => needs.to_sentence)
      end

      # The skills a feat grants by name that the character already has, which become a free skill instead.
      def self.reopened_skills(char, details)
        named = Array((details['grants'] || {})['skill']).map(&:to_s).reject { |skill| Pf2e::OPEN_SKILL_VALUES.include?(skill.downcase) }

        named.select { |skill| Pf2e.skill_reopens?(char, skill) }
      end

      # ------------------------------------------------------------------------------
      # Choices
      # ------------------------------------------------------------------------------

      # A row for each option `cg/option` takes, in the order it lists them, then each companion type the
      # character can't choose until they meet its access. Nil for a choice that isn't open.
      def self.choice_rows(char, name, filter)
        found = Pf2e.validate_feat_choice(char, name)
        return nil unless found.is_a?(Array)

        choice, block = found
        rows = Pf2e.choice_options(char, choice, block).map do |option|
          key = option_key(block, option)
          { name: option.to_s, key: key, text: key ? nil : OptionText.of(char, choice, block, option),
            facts: key ? [] : OptionText.facts(block, option), available: true, reason: nil }
        end
        rows.concat(locked_types(char, choice)) if companion_types?(block)

        rows.select { |row| matches?(filter, row[:name]) }
      end

      COMPANION_TYPES = { 'from' => 'companion_types' }.freeze

      def self.companion_types?(block)
        block.is_a?(Hash) && block['from'].to_s == 'companion_types'
      end

      def self.locked_types(char, choice)
        charclass = (char.pf2_base_info || {})['charclass']

        Companion.locked_types(char, choice).map do |label, access|
          needs = PrereqWords.lines(access, [ charclass ]).map(&:last).to_sentence
          { name: label, key: option_key(COMPANION_TYPES, label), available: false, reason: t('pf2e.cg_web_companion_needs', :type => label, :needs => needs) }
        end
      end

      # ------------------------------------------------------------------------------
      # Spells
      # ------------------------------------------------------------------------------

      # `<list>:<rank>`: a row for each spell the pick would take, asked of the same refusal the pick asks, so a
      # spell `addspell` would refuse isn't listed at all. Nil for a list the character doesn't have.
      def self.spell_rows(char, name, filter, replace)
        list, rank = name.split(':', 2)
        rank = spell_rank(rank)
        return nil unless SPELL_LISTS.include?(list) && rank

        names = case list
                when 'innate' then innate_candidates(char, rank, filter, replace)
                when 'makeshift' then makeshift_candidates(char, rank, filter, replace)
                else class_list_candidates(char, list, rank, filter, replace)
                end
        return nil unless names

        names.map { |spell| { name: spell, key: "spell:#{spell}", available: true, reason: nil } }
      end

      # 'cantrip', or a rank from 1 to 10 as text; nil for anything else.
      def self.spell_rank(word)
        return 'cantrip' if word.to_s.casecmp?('cantrip') || word.to_s == '0'

        (1..10).map(&:to_s).include?(word.to_s) ? word.to_s : nil
      end

      # The spells of a pool a pick at the rank could name and the filter leaves, sorted by name. A spell
      # written for another rank is left out here only because the rule would refuse it anyway.
      def self.spell_pool(pool, rank, filter)
        pool.select do |spell, details|
          base = details['base_level'].to_i
          fits = rank == 'cantrip' ? base.zero? : base.between?(1, rank.to_i)
          fits && matches?(filter, spell, details['traits'])
        end.keys.sort
      end

      def self.class_list_candidates(char, list, rank, filter, replace)
        charclass = (char.pf2_base_info || {})['charclass']
        caster_type = Pf2emagic.get_caster_type(charclass)
        return nil unless caster_type && list == (caster_type == 'prepared' ? 'spellbook' : 'repertoire')

        slots = (char.pf2_to_assign || {})[list]
        return nil unless slots.is_a?(Hash) && slots.key?(rank)

        pool = Pf2emagic.pickable_spells(char, charclass, rank)

        spell_pool(pool, rank, filter).select do |spell|
          Pf2emagic.spell_refusal(char, charclass, rank, replace, spell, true, pool).nil?
        end
      end

      def self.innate_candidates(char, rank, filter, replace)
        magic = char.magic
        grant = replace ? Pf2emagic::Entries.innate_for(magic, replace).first : Pf2emagic::Entries.pending_innate(magic).first
        return nil unless grant && Pf2emagic::SpellPick.cantrip?(grant['level']) == (rank == 'cantrip')

        pool = Pf2emagic.find_common_spells(char)

        spell_pool(pool, rank, filter).select do |spell|
          Pf2emagic.innate_refusal(char, rank, replace, spell, true, pool).nil?
        end
      end

      def self.makeshift_candidates(char, rank, filter, replace)
        open = (char.pf2_to_assign || {})[Staves::ASSIGN]
        return nil unless Staves.nexus?(char) && open.is_a?(Hash) && open.key?(rank)

        spells = Global.read_config('pf2e_spells') || {}
        book = Staves.spellbook_at(char, rank).select { |spell| matches?(filter, spell, (spells[spell] || {})['traits']) }

        # Replacing a spell with itself changes nothing, so it isn't offered.
        book.reject { |spell| spell.casecmp?(replace.to_s) }.sort.select { |spell| Staves.makeshift_choice(char, rank, replace, spell).ok? }
      end

      # ------------------------------------------------------------------------------
      # Cards
      # ------------------------------------------------------------------------------

      # The kind of card the options of a list have, by the list's own key in the choice.
      POOL_CARDS = { 'from_feats' => 'feat', 'from_spells' => 'spell', 'from_formulas' => 'item', 'from_weapons' => 'item' }.freeze

      # The same for a list worked out from the character, by its `from`. Domains, lessons, ancestries, skills,
      # and the rest have no card.
      SOURCE_CARDS = {
        'subclass_spell' => 'spell', 'deity_cleric_spells' => 'spell', 'secondary_gift_spells' => 'spell',
        'devotion_spells' => 'spell', 'companion_types' => 'minion', 'companion_specializations' => 'minion'
      }.freeze

      # The card an option opens, or nil: the one thing the option hands over. A shared name isn't enough, since
      # Armor Proficiency's Light isn't the spell and Ciith Armaments' Fangs isn't the feat.
      def self.option_key(block, option)
        return nil unless block.is_a?(Hash)

        kind = card_kind(block, option.to_s)
        # A companion type's sizes share its card: "Horse (Large)" opens Horse.
        option, = Companion.split_label(option) if companion_types?(block)
        name = kind && Lookup.canonical(kind, option)

        name ? Lookup.key(kind, name) : stage_key(block, option)
      end

      # The card of the advanced animal companion a named option makes the character's: Nimble opens Nimble Animal
      # Companion.
      def self.stage_key(block, option)
        return nil unless Pf2e.choice_option_def(block, option)&.empty?

        name = Lookup.canonical('minion', "#{option} Animal Companion")

        name && Lookup.key('minion', name)
      end

      def self.card_kind(block, option)
        pool = POOL_CARDS.keys.find { |key| block[key].is_a?(Hash) }
        return POOL_CARDS[pool] if pool
        return SOURCE_CARDS[block['from'].to_s.downcase] if block['from']

        named = Pf2e.choice_option_def(block, option)
        named && named_card_kind(named, option)
      end

      # A named option's kind: the feat or spell its grants name, or an action when it gives nothing of its own
      # (Champion's Reaction).
      def self.named_card_kind(named, option)
        return 'action' if (named.keys - [ 'prereq' ]).empty?

        grants = named['grants'].is_a?(Hash) ? named['grants'] : {}

        return 'feat' if names?(grants['feat'], option)
        return 'spell' if names?(grants['magic_stats'], option)

        nil
      end

      # Whether a grant names the option anywhere in it.
      def self.names?(grant, option)
        case grant
        when Hash then grant.values.any? { |inner| names?(inner, option) }
        when Array then grant.any? { |inner| names?(inner, option) }
        else grant.to_s.casecmp?(option)
        end
      end
    end
  end
end
