module AresMUSH
  module Pf2e

    # What the Level Advancement tab offers for each pick a level still owes, as plain data: one entry per pick, in
    # the order `Advancement::Outstanding` lists them. Every option comes from the rule that judges the pick
    # (`Raises.candidates`, `Options.choices`, `Chargen::Languages.selectable`), so the tab never offers one the game
    # would refuse. Long lists (feats, a large choice, a retrain) come page by page from `AdvanceOptions`.
    #
    # A kind of pick with no row in CONTROLS is made in the game: its entry is its line, marked `in_game`.
    module AdvanceControls

      WORDS = %w(pf2e.advance_web_boosts_hint pf2e.advance_web_partial_hint pf2e.advance_web_partial pf2e.advance_web_skills_hint pf2e.advance_web_lore_hint
                 pf2e.advance_web_training_hint pf2e.advance_web_training_lore_hint
                 pf2e.advance_web_language_hint pf2e.advance_web_class_feat_hint pf2e.advance_web_class_feat_hint_archetype
                 pf2e.advance_web_in_game pf2e.advance_web_familiar_approval pf2e.advance_web_companion_name_hint).freeze

      # What a skill list says over itself, and how it says to find a lore.
      SKILL_HINTS = {
        'free' => %w(pf2e.advance_web_skills_hint pf2e.advance_web_lore_hint),
        'untrained' => %w(pf2e.advance_web_training_hint pf2e.advance_web_training_lore_hint)
      }.freeze

      # An archetype's picks, by the kind `Advancement::Outstanding` names them and the type `advance/archetype` takes.
      ARCHETYPE_TYPES = { 'archetype_specialty' => 'specialty', 'archetype specialty choice' => 'specialtychoice',
                          'archetype key ability' => 'key ability', 'archetype deity' => 'deity',
                          'archetype_sanctification' => 'sanctification' }.freeze

      # Each takes the character, their state, and the kind's lines, and answers its entries without their shared
      # keys. `action` is the row the pick is sent to, and `type`, `feature`, and `choice` are what it's sent with.
      CONTROLS = {
        'class_option' => lambda { |_char, state, lines|
          names = Advancement::Outstanding.elements_of('class_option', state).map { |found| found['label'] }

          names.zip(lines).map do |name, line|
            { action: 'advance_option', line: line, feature: name, options: Advancement::Options.choices(state, name) }
          end
        },
        'feat_choice' => lambda { |char, _state, lines| AdvanceControls.feat_choices(char, lines) },
        'retrain' => lambda { |char, _state, lines| AdvanceControls.retrains(char, lines) },
        'feat' => lambda { |char, state, lines| AdvanceControls.feats(char, state, lines) },
        'raise_skill' => lambda { |_char, state, lines| AdvanceControls.skill_increases(state, lines) },
        'raise_skill_choice' => lambda { |_char, state, lines| [ AdvanceControls.skills(state, 'skill choice', lines.first) ] },
        'raise_ability' => lambda { |_char, state, lines| [ AdvanceControls.boosts(state).merge(line: lines.first) ] },
        'language' => lambda { |_char, state, lines| [ AdvanceControls.languages(state).merge(line: lines.first) ] },
        'familiar' => lambda { |char, _state, lines| [ AdvanceControls.familiar(char, lines.first) ] },
        'spellbook' => lambda { |char, _state, lines| AdvanceMagicControls.lists(char, 'spellbook', lines) },
        'repertoire' => lambda { |char, _state, lines| AdvanceMagicControls.lists(char, 'repertoire', lines) },
        'innate' => lambda { |char, _state, lines| AdvanceMagicControls.innate(char, lines) },
        'signature' => lambda { |char, _state, lines| AdvanceMagicControls.signatures(char, lines) }
      }.merge(
        # What an archetype's Dedication left open, each by the type `advance/archetype` takes.
        ARCHETYPE_TYPES.keys.to_h { |kind| [ kind, lambda { |_char, state, lines| [ AdvanceControls.archetype(state, kind, lines.first) ] } ] }
      ).freeze

      # Every open pick, from `[ kind, lines ]` pairs whose lines are already in the tab's words.
      def self.open(char, kinds)
        return [] if kinds.empty?

        state = CharState.of(char)

        kinds.flat_map do |kind, lines|
          control = CONTROLS[kind]
          next lines.map { |line| { kind: kind, line: line, in_game: true } } unless control

          control.call(char, state, lines).map { |entry| { kind: kind, in_game: false }.merge(entry) }
        end
      end

      # An archetype's pick: the values it would take, or why it can't be made yet, with nothing to choose.
      def self.archetype(state, kind, line)
        type = ARCHETYPE_TYPES.fetch(kind)
        found = Advancement::ArchetypePicks.selectable(state, type)
        blocked = found.is_a?(Err) ? ChargenView.plain(t(found.key, **CharState.symbolize(found.args))) : nil

        { action: 'advance_archetype', type: type, line: line, heading: 'Your Archetype', options: blocked ? [] : found, blocked: blocked }
      end

      # A familiar or pet the level gave them, whose details are set here, as chargen's tab sets them.
      def self.familiar(char, line)
        found = ChargenControls.familiar(char) || {}

        found.merge(action: 'set_familiar_detail', line: line,
                    approval: t('pf2e.advance_web_familiar_approval', :creature => found[:creature] || 'familiar'))
      end

      # The sentence over the picks made in the game, or nil when there are none.
      def self.in_game_line(entries)
        count = entries.count { |entry| entry[:in_game] }

        count.zero? ? nil : t('pf2e.advance_web_in_game', :count => count)
      end

      # Each open feat slot. A class feat says what else it can be spent on.
      def self.feats(char, state, lines)
        open = (state['to_assign']['feats'] || {}).select { |_type, slots| Advancement::Outstanding.open_marker?(slots) }

        open.zip(lines).map do |(type, slots), line|
          _key, label, = ChargenControls::FEAT_SLOTS.find { |key, _label, _heading| key == type }

          { action: 'select_advance_feat', line: line, type: type, label: label || type.to_s.capitalize,
            heading: ChargenControls.feat_heading(type), element: "feat:#{type}",
            count: Array(slots).count { |slot| slot.to_s.casecmp?('open') }, hint: type == 'charclass' ? class_feat_hint(char) : nil }
        end
      end

      def self.class_feat_hint(char)
        key = Pf2e.started_archetypes(char).empty? ? 'pf2e.advance_web_class_feat_hint' : 'pf2e.advance_web_class_feat_hint_archetype'

        t(key, :charclass => Pf2e.with_article((char.pf2_base_info || {})['charclass'].to_s.downcase))
      end

      # Each choice a feat or feature opened, as chargen's step 4 shows it. One with few options carries them.
      def self.feat_choices(char, lines)
        open = ChargenControls.step_choices(char).select { |choice| choice[:left].positive? }.to_h { |choice| [ choice[:name], choice ] }
        names = Pf2e.pending_feat_choices(char).select { |_name, slots| Advancement::Outstanding.open_marker?(slots) }.keys

        names.zip(lines).map do |name, line|
          found = open[name]
          next { line: line, in_game: true } unless found

          { action: 'choose_option', line: line, choice: name, element: found[:element], companion: found[:companion], count: found[:left],
            hint: found[:line], left_line: found[:left_line], made: found[:made], picks: found[:picks], rows: found[:rows] }
        end
      end

      # Each feat owed a retrain. They're made in order, so only the first has a list, or the reason it can't be
      # made yet.
      def self.retrains(char, lines)
        owed = Retrain.owed(char)
        blocked = owed && Retrain.dependents_block(char, owed)

        lines.each_with_index.map do |line, index|
          first = index.zero?

          { action: 'retrain_feat', line: line, element: first && !blocked ? 'retrain' : nil,
            blocked: first && blocked ? ChargenView.plain(blocked) : nil }
        end
      end

      # A skill increase of either type, with every skill it can be spent on. There are hundreds of lores, so when
      # an untrained one can be chosen, `lore_hint` says how to find it.
      def self.skills(state, type, line, slot: nil, count: 1)
        candidates = Advancement::Raises.candidates(state, type, slot)
        hidden = candidates.any? { |one| one['lore'] && one['from'] == 'untrained' }
        hint, lore_hint = SKILL_HINTS.fetch(slot, SKILL_HINTS['free'])

        { action: 'advance_raise', line: line, type: type, slot: slot, count: count, candidates: candidates,
          hint: t(hint), lore_hint: hidden ? t(lore_hint) : nil }
      end

      # An increase to any skill and one only for an untrained skill are listed apart. `lines` has one for each
      # kind the level owes, in the order of `Raises::SKILL_SLOTS`.
      def self.skill_increases(state, lines)
        open = Array(state['to_assign']['raise skill']).select { |token| Pf2e.open_skill_token?(token) }
        owed = Advancement::Raises::SKILL_SLOTS.transform_values { |takes| open.count(&takes) }.select { |_slot, count| count.positive? }

        owed.zip(lines).map { |(slot, count), line| skills(state, 'skill', line, slot: slot, count: count) }
      end

      # The level's attribute boosts, made all at once, with each attribute's modifier now and after a boost.
      def self.boosts(state)
        scores = state['ability_scores'] || {}

        { action: 'advance_raise', type: 'attributes', count: Advancement::Raises::BOOSTS_PER_LEVEL,
          attributes: Array(state['abilities']).map do |name|
            { name: name, now: modifier(scores[name]), after: modifier(Pf2eAbilities.boosted_score(scores[name], 1)) }
          end,
          hint: t('pf2e.advance_web_boosts_hint'), partial_hint: t('pf2e.advance_web_partial_hint') }
      end

      # "+4", or "+4, with a partial boost" for a score a partial boost left odd.
      def self.modifier(score)
        score = score.to_i
        mod = Pf2eAbilities.abilmod(score)
        shown = mod.negative? ? mod.to_s : "+#{mod}"

        score > 18 && score.odd? ? t('pf2e.advance_web_partial', :modifier => shown) : shown
      end

      def self.languages(state)
        count = Array(state['to_assign'][Advancement::Languages::SLOT]).count { |slot| slot.to_s.casecmp?('open') }
        known = (Array(state['sheet']['languages']) + Array(state['advancement']['languages'])).map { |name| name.to_s.downcase }
        options = Chargen::Languages.selectable(state).reject { |name| known.include?(name.downcase) }.sort

        { action: 'advance_language', count: count, count_line: t('pf2e.cg_web_languages_left', :count => count),
          groups: ChargenControls.language_option_groups(state, options),
          hint: t('pf2e.advance_web_language_hint', :groups => ChargenControls.language_groups(state)) }
      end
    end
  end
end
