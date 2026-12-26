module AresMUSH
  module Pf2e

    # What the chargen tab offers a player to choose on steps 1 to 4, as plain data. Every option
    # list comes from the same rule that will judge the pick (`BaseInfo`'s options, `Boosts.slot_options`,
    # `Skills.candidates`, `Languages.selectable`), so the tab never offers a choice the game would refuse.
    # Whether the step can be finished is `Lifecycle.missing_base_info` for basic information and
    # `Chargen::Outstanding` for the rest. Step 4's long lists (a feat slot's candidates, a large choice) come
    # page by page from `ChargenOptions` instead.
    module ChargenControls

      INFO_FIELDS = %w(ancestry heritage background charclass specialize specialize_info alignment deity sanctification).freeze

      # The headings step 1 groups its fields under, in INFO_FIELDS order.
      INFO_SECTIONS = [ [ 'Ancestry', %w(ancestry heritage) ], [ 'Background', %w(background) ],
                        [ 'Class', %w(charclass specialize specialize_info) ],
                        [ 'Faith', %w(alignment deity sanctification) ] ].freeze

      # A piece of basic information shows once it applies to the class, and once what it depends on is set. A
      # deity always shows: a character whose class and background need none may still follow one.
      SHOWN = {
        'specialize' => lambda { |state, base| Chargen::Lifecycle.needs_specialty?(state, base['charclass']) },
        'specialize_info' => lambda { |state, base| Chargen::Lifecycle.needs_specialty_choice?(state, base['charclass'], base['specialize']) },
        'sanctification' => lambda { |_state, base| Chargen::BaseInfo.uses_sanctification?(base['charclass']) }
      }.freeze

      # A field that applies but can't be chosen until another one is, by the reason its options give: shown with
      # no options and this line rather than left out. A cleric's sanctifications come from their deity.
      INFO_WAITING = { :sanctification_needs_deity => 'pf2e.cg_web_sanctification_wait' }.freeze

      BOOST_SOURCES =[ [ 'ancestry', 'Ancestry' ], [ 'background', 'Background' ], [ 'charclass', 'Class' ],
                        [ 'free', 'Free Boosts' ] ].freeze

      # Skill choices a class, background, or specialty gives, with the type `skill/set` names them by.
      SKILL_CHOICES = [ [ 'bg skill choice', 'bgchoice' ], [ 'class skill choice', 'classchoice' ],
                        [ 'specialty skill choice', 'specialtychoice' ] ].freeze

      # The word `commit` takes to finish each step, and the step it opens.
      NEXT = {
        'info' => { 'commit' => 'info', 'title' => 'Attributes' },
        'attributes' => { 'commit' => 'attributes', 'title' => 'Skills and Languages' },
        'skills' => { 'commit' => 'skills', 'title' => 'Feats and Magic' }
      }.freeze

      # Going back from a step reopens the one before it, with `cg/restore`.
      BACK = {
        'attributes' => { 'checkpoint' => 'info', 'title' => 'Basic Information', 'warning' => 'pf2e.cg_web_back_info' },
        'skills' => { 'checkpoint' => 'attributes', 'title' => 'Attributes', 'warning' => 'pf2e.cg_web_back_attributes' },
        'feats' => { 'checkpoint' => 'skills', 'title' => 'Skills and Languages', 'warning' => 'pf2e.cg_web_back_skills' }
      }.freeze

      STEPS = {
        'info' => lambda { |char, state| ChargenControls.info(char, state) },
        'attributes' => lambda { |char, state| ChargenControls.attributes(char, state) },
        'skills' => lambda { |char, state| ChargenControls.skills(char, state) },
        'feats' => lambda { |char, state| ChargenControls.feats(char, state) }
      }.freeze

      # Each feat slot step 4 can show: its type, what the tab calls it, and the picker's heading.
      FEAT_SLOTS = [ [ 'ancestry', 'Ancestry', 'Choose an Ancestry Feat' ], [ 'charclass', 'Class', 'Choose a Class Feat' ],
                     [ 'skill', 'Skill', 'Choose a Skill Feat' ], [ 'general', 'General', 'Choose a General Feat' ] ].freeze

      # The words step 4 shows.
      FEAT_WORDS = %w(pf2e.cg_web_back_skills pf2e.cg_web_locked_featskills pf2e.cg_web_took_feat pf2e.cg_web_chose_option
                      pf2e.cg_web_left_feat pf2e.cg_web_left_feat_choice pf2e.cg_web_left_commit_featskills
                      pf2e.cg_web_choice_line pf2e.cg_web_choice_left pf2e.cg_web_feat_search pf2e.cg_web_feat_show_all
                      pf2e.cg_web_feat_card_hint pf2e.cg_web_feats_none_match pf2e.cg_web_feat_needs pf2e.cg_web_feat_unmet
                      pf2e.cg_web_feat_reopens pf2e.cg_web_choice_search pf2e.cg_web_companion_hint pf2e.cg_web_companion_go
                      pf2e.cg_web_companion_needs pf2e.cg_web_companion_stats pf2e.cg_web_featskills
                      pf2e.cg_web_featskills_first pf2e.cg_web_no_such_list).freeze

      def self.editable_step?(step)
        STEPS.key?(step)
      end

      # The controls for the step a character is at, or nil for a step with none.
      def self.of(char, step)
        return nil unless editable_step?(step)

        state = CharState.of(char)

        STEPS[step].call(char, state).merge(next: NEXT[step] ? finish(char, state, step) : nil, back: back(step))
      end

      def self.needs_deity?(state, base)
        Chargen::Lifecycle.needs_deity?(state, base['charclass']) || Chargen::Lifecycle.background_needs_deity?(state, base['background'])
      end

      # ------------------------------------------------------------------------------
      # Step 1
      # ------------------------------------------------------------------------------

      def self.info(char, state)
        base = state['base_info']

        fields = INFO_FIELDS.filter_map do |element|
          next if SHOWN[element] && !SHOWN[element].call(state, base)

          spec = Chargen::BaseInfo::ELEMENTS[element]
          next if Chargen::BaseInfo.unmet_prerequisite(state, spec)

          # The alignments cg/info lists: what the class, specialty, and deity each allow.
          options = element == 'alignment' ? ChargenInfo.allowed_alignments(char) : spec['options'].call(state)
          waiting = options.is_a?(Err) ? INFO_WAITING[options.code] : nil
          next if options.is_a?(Err) && !waiting

          { element: element, label: info_label(element, base['charclass']), value: state[spec['store']][element].presence,
            options: waiting ? [] : Array(options), waiting: waiting ? t(waiting) : nil }
        end

        no_deity = base['charclass'].present? && base['background'].present? && !needs_deity?(state, base)

        sections = INFO_SECTIONS.filter_map do |label, elements|
          shown = fields.select { |field| elements.include?(field[:element]) }
          shown.empty? ? nil : { label: label, fields: shown }
        end

        { fields: fields, sections: sections, intro: t('pf2e.cg_web_info_hint'),
          notes: [ no_deity ? t('pf2e.cg_web_no_deity') : nil ].compact }
      end

      def self.info_label(element, charclass)
        specialty = (Global.read_config('pf2e', 'subclass_names') || {})[charclass.to_s] || 'Specialty'

        { 'ancestry' => 'Ancestry', 'heritage' => 'Heritage', 'background' => 'Background', 'charclass' => 'Class',
          'specialize' => specialty, 'specialize_info' => "#{specialty} Option", 'alignment' => 'Alignment',
          'deity' => 'Deity', 'sanctification' => 'Sanctification' }.fetch(element)
      end

      # ------------------------------------------------------------------------------
      # Step 2
      # ------------------------------------------------------------------------------

      def self.attributes(char, state)
        working = state['boosts_working'] || {}

        sources = BOOST_SOURCES.filter_map do |source, label|
          next unless working.key?(source)

          options = Chargen::Boosts.slot_options(state, source)
          slots = Array(working[source]).each_with_index.map do |slot, index|
            options[index] ? { open: true, options: options[index] } : { value: slot.to_s }
          end

          { source: source, label: label, lines: boost_lines(state, source), slots: slots }
        end

        { boosts: sources, notes: [ t('pf2e.cg_web_modifiers_hint') ] }
      end

      # The sentences that say where a source's boosts come from.
      def self.boost_lines(state, source)
        base = state['base_info']

        case source
        when 'ancestry'
          flaw = state['config'].read('pf2e_ancestry', base['ancestry'], 'abl_flaw')
          [ t('pf2e.cg_web_boost_ancestry', :ancestry => base['ancestry'].to_s.downcase),
            flaw.present? ? t('pf2e.cg_web_boost_flaw', :attribute => flaw) : nil ].compact
        when 'background' then [ t('pf2e.cg_web_boost_background', :background => base['background']) ]
        when 'charclass' then [ t('pf2e.cg_web_boost_class', :charclass => base['charclass'].to_s.downcase) ]
        else [ t('pf2e.cg_web_boost_free') ]
        end
      end

      # ------------------------------------------------------------------------------
      # Step 3
      # ------------------------------------------------------------------------------

      def self.skills(char, state)
        to_assign = state['to_assign'] || {}
        charclass = state['base_info']['charclass']

        choices = SKILL_CHOICES.filter_map do |key, type|
          choice = to_assign[key]
          next unless choice.is_a?(Hash)

          selected = choice['selected'].to_s.casecmp?('open') ? nil : choice['selected'].presence

          { type: type, line: t('pf2e.cg_web_skill_choice', :source => choice_source(type, charclass)),
            selected: selected, options: Array(choice['options']).sort,
            note: selected && choice['duplicate'] ? t('pf2e.cg_web_skill_duplicate', :skill => selected) : nil }
        end

        open_skills = Array(to_assign['open skills']).count('open')
        trained = char.skills.to_a.reject { |skill| skill.prof_level.to_s.blank? || skill.prof_level == 'untrained' }

        { choices: choices,
          free: { count: open_skills,
                  line: open_skills.positive? ? t('pf2e.cg_web_free_skills', :count => open_skills) : nil,
                  candidates: open_skills.positive? ? Chargen::Skills.candidates(state) : [] },
          trained: trained.sort_by(&:name).map do |skill|
            { name: skill.name, rank: skill.prof_level.to_s.capitalize, remove: removable_type(skill.name, to_assign) }
          end,
          languages: languages(char, state, to_assign),
          notes: [ t('pf2e.cg_web_skill_search_hint') ] }
      end

      def self.choice_source(type, charclass)
        case type
        when 'bgchoice' then 'background'
        when 'classchoice' then 'class'
        else ChargenStep.base_info_word('specialize', charclass)
        end
      end

      # The type a chosen skill is taken back with, or nil for one the character didn't choose here.
      def self.removable_type(name, to_assign)
        return 'free' if Array(to_assign['open skills']).include?(name)

        found = SKILL_CHOICES.find { |key, _type| to_assign[key].is_a?(Hash) && to_assign[key]['selected'] == name }
        found&.last
      end

      def self.languages(char, state, to_assign)
        slots = Array(to_assign['open languages'])
        open = slots.count('open')
        chosen = slots - [ 'open' ]
        known = DraftSheet.of(char).languages.uniq.sort
        options = open.positive? ? (Chargen::Languages.selectable(state) - known).sort : []

        { known: known.map { |name| { name: name, rarity: language_rarity(state, name), removable: chosen.include?(name) } },
          count: open,
          line: open.positive? ? t('pf2e.cg_web_languages_left', :count => open) : nil,
          options: options,
          groups: language_option_groups(state, options),
          hint: t('pf2e.cg_web_language_hint', :groups => language_groups(state)) }
      end

      # The languages a player may learn under a heading for each group, in the order pf2e.can_select_language
      # lists the groups: `[ { label: "Common", options: [...] }, ... ]`.
      def self.language_option_groups(state, options)
        Array(state['config'].read('pf2e', 'can_select_language')).filter_map do |group|
          label = group.to_s.capitalize
          names = options.select { |name| language_rarity(state, name) == label }
          names.empty? ? nil : { label: label, options: names }
        end
      end

      # "Common", "Uncommon", "Rare", or "Secret": the group a language is listed under. Nil for one the config
      # doesn't list.
      def self.language_rarity(state, name)
        group, _name = Chargen::Languages.listing(state['config'], name)
        group&.capitalize
      end

      # The language groups a player may choose from in chargen, as a phrase: "common or uncommon".
      def self.language_groups(state)
        Array(state['config'].read('pf2e', 'can_select_language')).to_sentence(:two_words_connector => ' or ', :last_word_connector => ', or ')
      end

      # ------------------------------------------------------------------------------
      # Step 4
      # ------------------------------------------------------------------------------

      def self.feat_heading(type)
        found = FEAT_SLOTS.find { |key, _label, _heading| key == type.to_s }

        found ? found[2] : "Choose a #{type.to_s.capitalize} Feat"
      end

      # The parts step 4 is split into, each shown only when the character has something in it.
      PARTS = [ [ 'feats', 'Feats' ], [ 'spells', 'Spells' ], [ 'familiar', 'Familiar or Pet' ],
                [ 'companion', 'Animal Companion' ] ].freeze

      def self.feats(char, state)
        choices = step_choices(char)
        companion_choice = choices.find { |choice| choice[:companion] && choice[:left].positive? }

        found = { slots: feat_slots(char, state),
                  choices: choices.reject { |choice| choice[:companion] }.map { |choice| choice.except(:companion) },
                  companion: companion(char, companion_choice), featskills: featskills(char, state),
                  spells: spells(char), familiar: familiar(char),
                  left: Chargen::Outstanding.items(char).map { |item| web_line(item, char) },
                  words: { search: t('pf2e.cg_web_feat_search'), show_all: t('pf2e.cg_web_feat_show_all'),
                           card_hint: t('pf2e.cg_web_feat_card_hint'), none_match: t('pf2e.cg_web_feats_none_match'),
                           choice_search: t('pf2e.cg_web_choice_search'), featskills_first: t('pf2e.cg_web_featskills_first'),
                           companion_go: companion_choice ? t('pf2e.cg_web_companion_go') : nil } }

        found.merge(parts: PARTS.select { |key, _label| key == 'feats' || found[key.to_sym] }.map { |key, label| { key: key, label: label } })
      end

      # Each kind of feat with a slot open or a feat in it, and the feats it holds.
      def self.feat_slots(char, state)
        open = (state['to_assign'] || {})['feats'] || {}
        held = DraftSheet.of(char).feats_by_bucket
        words = Chargen::Outstanding::FEAT_TYPES.to_h

        FEAT_SLOTS.filter_map do |type, label, heading|
          count = Array(open[type]).count { |slot| slot.to_s.casecmp?('open') }
          feats = Array(held[type])
          next if count.zero? && feats.empty?

          { type: type, label: label, heading: heading, element: "feat:#{type}", open: count,
            line: count.positive? ? t('pf2e.cg_web_left_feat', :type => words.fetch(type, type)) : nil,
            feats: feats.map { |name| { name: name, key: "feat:#{name}" } } }
        end
      end

      # Each feat or class choice, made or not, with the picks made so far and their cards. One with a pick still
      # open carries its options when the game would list them in full; a longer one opens the searchable picker.
      # A companion's type always carries them, for the type grid.
      def self.step_choices(char)
        Pf2e.pending_feat_choices(char).filter_map do |name, slots|
          block = Pf2e.find_choice_block(char, name)
          next unless block

          left = slots.count { |slot| slot.to_s.casecmp?('open') }
          picked = slots.map(&:to_s).reject { |slot| slot.casecmp?('open') }

          choice = { name: name, element: "choice:#{name}", companion: ChargenOptions.companion_types?(block),
                     left: left, made: picked.empty? ? nil : t('pf2e.cg_web_choice_made', :picks => picked.to_sentence),
                     picks: picked.map { |pick| { name: pick, key: ChargenOptions.option_key(block, pick) } },
                     line: nil, left_line: nil, rows: nil }
          next choice if left.zero?

          rows = ChargenOptions.choice_rows(char, name, '')

          choice.merge(line: t('pf2e.cg_web_choice_line', :choice => name, :summary => Pf2e.with_article(Pf2e.choice_summary(block))),
                       left_line: left > 1 ? t('pf2e.cg_web_choice_left', :count => left) : nil,
                       rows: choice[:companion] || rows.size <= Pf2e::CHOICE_INLINE_LIMIT ? rows : nil)
        end
      end

      # The animal companion: its type to choose, or once chosen, its stats at the character's level.
      def self.companion(char, choice)
        record = Companion.list(char).first
        return nil unless choice || record

        feat = (record && record['source'].presence) || choice[:name]

        { choice: choice ? choice[:name] : nil, element: choice ? choice[:element] : nil,
          hint: t('pf2e.cg_web_companion_hint', :feat => feat), rows: choice ? choice[:rows] : nil,
          stats: companion_stats(char, record), name: companion_name(char) }
      end

      # The companion's name to set, once the character has a companion `companion/name` would name. It's called
      # by its type ("Your wolf's name"), or "companion" until a type is chosen.
      def self.companion_name(char)
        main = Companion.main(char)
        return nil unless main

        word = main['type'].present? ? main['type'].to_s.downcase : 'companion'

        { label: t('pf2e.cg_web_companion_name_label', :creature => word), value: Companion.name_of(char, main).presence,
          hint: t('pf2e.cg_web_companion_name_hint', :creature => word) }
      end

      # ------------------------------------------------------------------------------
      # Step 4: spells
      # ------------------------------------------------------------------------------

      # A class's list by what the player calls it: [ heading, panel title, the words of its line ]. A witch's
      # spellbook is the familiar.
      SPELL_LIST_WORDS = { 'repertoire' => [ 'Repertoire', 'Your Repertoire', 'repertoire' ],
                           'spellbook' => [ 'Spellbook', 'Your Spellbook', 'spellbook' ],
                           'familiar' => [ 'Spells Your Familiar Knows', "Your Familiar's Spells", 'familiar' ] }.freeze

      MAKESHIFT_HEADINGS = { 'cantrip' => "Choose the Staff's Cantrip", '1' => "Choose the Staff's 1st-Rank Spell" }.freeze

      # Every spell pick step 4 has: each class list by rank, innate spells, a makeshift staff, and a divine font.
      # Nil for a character with none of them.
      def self.spells(char)
        return nil unless AresMUSH.const_defined?('Pf2emagic')

        to_assign = char.pf2_to_assign || {}
        found = { lists: %w(repertoire spellbook).filter_map { |list| spell_list(char, list, to_assign[list]) },
                  innate: innate(char), makeshift: makeshift(char, to_assign), font: font(char, to_assign),
                  words: { search: t('pf2e.cg_web_spell_search'), none_match: t('pf2e.cg_web_spells_none_match'),
                           card_hint: t('pf2e.cg_web_spell_card_hint'), no_spells: t('pf2e.cg_web_no_spells') } }

        found[:lists].empty? && !found[:innate] && !found[:makeshift] && !found[:font] ? nil : found
      end

      def self.familiar_spellbook?(char)
        (Familiar.main_source(char) || {})['kind'] == 'spellbook'
      end

      # A spellbook or repertoire: how many spells it takes at each rank, the ranks with picks left, and the spells
      # chosen, each of which a pick can replace.
      def self.spell_list(char, list, slots)
        return nil unless slots.is_a?(Hash)

        ranks = slots.keys.select { |rank| ChargenOptions.spell_rank(rank) == rank.to_s }.sort_by { |rank| ChargenView.rank_order(rank) }
        return nil if ranks.empty?

        heading, title, words = SPELL_LIST_WORDS[list == 'spellbook' && familiar_spellbook?(char) ? 'familiar' : list]
        charclass = (char.pf2_base_info || {})['charclass'].to_s

        open = ranks.filter_map do |rank|
          count = Array(slots[rank]).count { |slot| slot.to_s.casecmp?('open') }
          next if count.zero?

          { rank: rank, element: "spell:#{list}:#{rank}", heading: spell_heading(rank), count: count, line: spells_left(rank, count) }
        end

        { list: list, class: charclass.downcase, heading: heading, title: title,
          line: t("pf2e.cg_web_spells_#{words}", :counts => spell_counts(slots.slice(*ranks))), open: open,
          spells: ranks.flat_map { |rank| picked(slots[rank]).map { |spell| spell_row(list, rank, spell) } } }
      end

      def self.picked(slots)
        Array(slots).map(&:to_s).reject { |slot| slot.blank? || slot.casecmp?('open') }.sort
      end

      # "10 cantrips and 5 1st-rank spells": every pick at each rank, chosen or not, cantrips first.
      def self.spell_counts(slots)
        slots.keys.sort_by { |rank| ChargenView.rank_order(rank) }.map do |rank|
          count = Array(slots[rank]).size
          next t('pf2e.cg_web_spell_count_cantrips', :count => count) if rank.to_s == 'cantrip'

          t('pf2e.cg_web_spell_count_rank', :count => count, :rank => rank_words(rank))
        end.to_sentence
      end

      def self.spells_left(rank, count)
        return t('pf2e.cg_web_spells_left_cantrips', :count => count) if rank.to_s == 'cantrip'

        t('pf2e.cg_web_spells_left_rank', :count => count, :rank => rank_words(rank))
      end

      # "1st-rank"
      def self.rank_words(rank)
        "#{Pf2emagic.ordinal_level(rank.to_i)}-rank"
      end

      def self.spell_heading(rank)
        rank.to_s == 'cantrip' ? 'Choose a Cantrip' : "Choose a #{Pf2emagic.ordinal_level(rank.to_i)}-Rank Spell"
      end

      def self.spell_rank_label(rank)
        rank.to_s == 'cantrip' ? 'Cantrip' : Pf2emagic.ordinal_level(rank.to_i)
      end

      # A chosen spell, with the list a pick replacing it opens.
      def self.spell_row(list, rank, spell)
        { rank: rank, rank_label: spell_rank_label(rank), name: spell, key: "spell:#{spell}", element: "spell:#{list}:#{rank}",
          replace_heading: "Replace #{spell}", replace_line: t('pf2e.cg_web_spell_replace_line', :spell => spell) }
      end

      # 'cantrip', or a rank as text.
      def self.rank_key(level)
        Pf2emagic::SpellPick.cantrip?(level) ? 'cantrip' : level.to_i.to_s
      end

      # Innate spells: the first still to choose, which `addspell innate` fills next, each later one as a line,
      # and the ones chosen.
      def self.innate(char)
        grants = Pf2emagic::Entries.innate_grants(char.magic)
        return nil if grants.empty?

        pending = grants.select { |grant| grant['name'].to_s.casecmp?('open') }
        first = pending.first

        { heading: 'Innate Spells', title: 'Your Innate Spells',
          open: first ? [ { rank: rank_key(first['level']), element: "spell:innate:#{rank_key(first['level'])}",
                            heading: 'Choose an Innate Spell', line: innate_line(first) } ] : [],
          lines: pending.drop(1).map { |grant| innate_line(grant) },
          spells: (grants - pending).sort_by { |grant| [ ChargenView.rank_order(rank_key(grant['level'])), grant['name'].to_s ] }
                                    .map { |grant| spell_row('innate', rank_key(grant['level']), grant['name'].to_s) } }
      end

      # What an innate spell still to choose may be, from its grant's rank and tradition.
      def self.innate_line(grant)
        rank = rank_key(grant['level'])
        tradition = grant['tradition'].to_s
        any = tradition.empty? ? '_any' : ''

        return t("pf2e.cg_web_innate_left_cantrip#{any}", :tradition => tradition) if rank == 'cantrip'

        t("pf2e.cg_web_innate_left_rank#{any}", :tradition => tradition, :rank => rank_words(rank))
      end

      # A Staff Nexus wizard's makeshift staff: its cantrip and 1st-rank spell, which come from the spellbook.
      def self.makeshift(char, to_assign)
        open = to_assign[Staves::ASSIGN]
        return nil unless open.is_a?(Hash) && Staves.nexus?(char)

        picks = Staves.makeshift_picks(char)
        left = Staves::MAKESHIFT_SLOTS.select { |slot| open.key?(slot) && !picks.key?(slot) }

        { heading: 'Makeshift Staff', title: 'Your Makeshift Staff', line: t('pf2e.cg_web_makeshift_line'),
          wait: left.any? { |slot| Staves.spellbook_at(char, slot).empty? } ? t('pf2e.cg_web_makeshift_wait') : nil,
          open: left.map { |slot| { rank: slot, element: "spell:makeshift:#{slot}", heading: MAKESHIFT_HEADINGS.fetch(slot) } },
          spells: Staves::MAKESHIFT_SLOTS.select { |slot| picks.key?(slot) }.map { |slot| spell_row('makeshift', slot, picks[slot].to_s) } }
      end

      # A divine font: the fonts the character can choose while it's open, or the one chosen.
      def self.font(char, to_assign)
        fonts = to_assign['divine font']
        chosen = char.magic&.divine_font.presence
        return nil unless fonts.is_a?(Array) || chosen

        options = fonts.is_a?(Array) ? fonts.map { |one| { value: one, label: Pf2e.pretty_string(one.to_s) } } : []
        named = options.map { |one| one[:label] }.to_sentence(:two_words_connector => ' or ', :last_word_connector => ', or ')

        { heading: 'Divine Font', options: options, line: options.empty? ? nil : t('pf2e.cg_web_left_divine_font', :options => named),
          chosen: chosen && options.empty? ? t('pf2e.cg_web_font_chosen', :font => Pf2e.pretty_string(chosen)) : nil }
      end

      # ------------------------------------------------------------------------------
      # Step 4: the familiar or pet
      # ------------------------------------------------------------------------------

      # The familiar's details as they stand, the forms, the specific familiars `familiar/specific` would take
      # (None first), the choices a specific familiar asks for, and a plain pet's two abilities with the speeds
      # Fast Movement could raise beside each other ability. Nil for a character with no familiar or pet.
      def self.familiar(char)
        return nil unless Familiar.main_source(char)

        pet = Familiar::Choices.plain_pet?(char)
        creature = pet ? 'pet' : 'familiar'
        shown = Familiar.details(char)

        { creature: creature, title: pet ? 'Your Pet' : 'Your Familiar',
          fields: familiar_fields(shown, creature), specific: specific_familiar(char, shown),
          choices: familiar_choices(char, shown), pet: pet ? pet_abilities(char, shown) : nil,
          rows: (ChargenView.familiar(char) || {})[:rows] || [],
          approval: t('pf2e.cg_web_familiar_approval', :creature => creature) }
      end

      def self.familiar_fields(shown, creature)
        [ { field: 'name', label: 'Name', value: shown['name'].presence, hint: t('pf2e.cg_web_familiar_name_hint', :creature => creature) },
          { field: 'species', label: 'Species', value: shown['species'].presence,
            hint: t('pf2e.cg_web_familiar_species_hint', :creature => creature) },
          { field: 'form', label: 'Form', value: shown['form'].presence, hint: t('pf2e.cg_web_familiar_form_hint'),
            options: Familiar::Details.forms.map { |form| { value: form, label: form.to_s.capitalize } } } ]
      end

      def self.specific_familiar(char, shown)
        return nil if Familiar::Choices.fixed_source(char)

        allowed = Familiar::Choices.specific_names.select { |name| Familiar::Choices.specific(char, name).ok? }

        { value: shown['specific'].presence, options: [ 'None' ] + allowed, hint: t('pf2e.cg_web_familiar_specific_hint') }
      end

      def self.familiar_choices(char, shown)
        made = shown['choices'] || {}

        Familiar::Choices.open_choices(char, shown).map do |word, asked|
          { word: word, label: t(asked['label']).to_s.sub(/\A\p{L}/) { |first| first.upcase }, value: made[word],
            options: Array(asked['options']) }
        end
      end

      def self.pet_abilities(char, shown)
        names = Familiar::Choices.pet_ability_names
        choosing = names.select { |name| (Global.read_config('pf2e_familiar_abilities', name) || {})['choice'] }

        { options: names, choice: choosing, value: Array(shown['pet_abilities']),
          speeds: names.to_h { |name| [ name, Familiar::Choices.speeds_with(char, [ { 'name' => name } ]) ] },
          hint: t('pf2e.cg_web_pet_abilities_hint') }
      end

      # "Young Wolf", and the facts a player reads to judge it: size, Hit Points, Speeds, senses, attacks,
      # trained skills, and its support benefit (as HTML, from its config text).
      def self.companion_stats(char, record)
        found = record ? Companion.stats(char, record) : nil
        return nil unless found

        moving = (found['speeds'] || {}).map { |movement, feet| movement == 'land' ? "#{feet.to_i} feet" : "#{movement} #{feet.to_i} feet" }
        trained = (found['skills'] || {}).reject { |_skill, held| held['rank'].to_s.blank? || held['rank'] == 'untrained' }.keys

        facts = [ [ 'Size', found['size'] ], [ 'Hit Points', found['hp'].to_s ], [ 'Speed', moving.join(', ') ],
                  [ 'Senses', Array(found['senses']).join(', ') ] ]
        Array(found['attacks']).each do |attack|
          traits = Array(attack['traits'])
          facts << [ attack['name'], traits.empty? ? Companion.damage(attack) : "#{Companion.damage(attack)} (#{traits.join(', ')})" ]
        end
        facts << [ 'Trained in', trained.to_sentence ]

        rows = facts.reject { |_label, value| value.blank? }.map { |label, value| { label: label, value: value } }
        rows << { label: 'Support benefit', html: Companion::ProfileView.html(found['support']) } if found['support'].present?

        { title: "#{found['stage'].to_s.capitalize} #{record['type']}",
          line: t('pf2e.cg_web_companion_stats', :type => record['type'].to_s.downcase), facts: rows }
      end

      # A skill a feat reopened: the free skill to choose, and whether the skills can be locked in again.
      def self.featskills(char, state)
        return nil if char.pf2_skills_locked

        left = Chargen::Outstanding.items(char).select { |found| found['kind'] == 'skills' }

        { line: t('pf2e.cg_web_featskills'), ready: left.empty?, lines: left.map { |found| web_line(found) },
          candidates: left.empty? ? [] : Chargen::Skills.candidates(state), search: t('pf2e.cg_web_skill_search'),
          hint: t('pf2e.cg_web_skill_search_hint'), commit: 'featskills' }
      end

      # ------------------------------------------------------------------------------
      # Going on, and going back
      # ------------------------------------------------------------------------------

      # Whether the step can be finished, and what's left in it if not.
      def self.finish(char, state, step)
        lines = step == 'info' ? missing_info(state) : Chargen::Outstanding.items(char).select { |found| found['step'] == step }.map { |found| web_line(found) }
        row = NEXT[step]

        { ready: lines.empty?, lines: lines, commit: row['commit'], title: row['title'],
          warning: t('pf2e.cg_web_lock_warning', :stage => ChargenStep.stage_words(row['commit'])) }
      end

      def self.missing_info(state)
        stem_args = Chargen::Lifecycle.missing_args(state)

        Chargen::Lifecycle.missing_base_info(state).map do |stem|
          ChargenView.plain(t("pf2e.#{stem}", **(stem_args[stem] || {})))
        end
      end

      # An open choice as the tab says it: the game's line without its command, where the locale has one. A
      # witch's spellbook is the familiar's spells.
      def self.web_line(found, char = nil)
        key = found['key'].sub('pf2e.cg_todo_', 'pf2e.cg_web_left_')
        key = 'pf2e.cg_web_left_familiar_spells' if key == 'pf2e.cg_web_left_spellbook' && char && familiar_spellbook?(char)

        return ChargenView.plain(Chargen::Outstanding.line(found, :plain)) unless I18n.exists?(key)

        ChargenView.plain(t(key, **found['args'].transform_keys(&:to_sym)))
      end

      def self.back(step)
        row = BACK[step]
        return nil unless row

        { checkpoint: row['checkpoint'], title: row['title'], question: t('pf2e.cg_web_back_title', :step => row['title'].downcase),
          warning: t(row['warning']) }
      end
    end
  end
end
