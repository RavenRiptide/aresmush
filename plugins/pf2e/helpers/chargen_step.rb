module AresMUSH
  module Pf2e

    # One chargen pick, made the same way from the game and from the portal.
    #
    #   result = ChargenStep.run(char, 'train_skill', 'type' => 'free', 'skill' => 'Stealth')
    #   result.outcome   # Ok or Err, as CharacterService returns it
    #   result.notices   # what committing a stage reported (ChargenNotices#to_a)
    #
    # The runner asks whether the character may make the pick yet, records it as one step of the draft so
    # `cg/undo` can take it back, runs the transformation, saves what it changed, and carries out what the
    # pick sets off (a boost's score, a commit's setup, a restore's snapshot). It prints nothing: a command
    # emits the result, and the portal renders it.
    module ChargenStep

      Result = Struct.new(:outcome, :notices)

      FAMILIAR_FIELDS = %w(name species form).freeze

      # A familiar's or companion's detail is a step of the draft in chargen and during a level, when nothing goes
      # to staff until the draft is finished. Otherwise it isn't: the change goes to staff in a request, which
      # taking the step back couldn't take back too.
      IN_A_DRAFT = lambda { |char| !char.is_approved? || char.advancing }

      # Opening, throwing away, or finishing a level isn't a step of its draft: each starts or ends the draft.
      NEVER = lambda { |_char| false }

      # Why a character can't make a pick yet: nil, or the Err the player sees. A row lists its checks in the
      # order they're asked, and the first refusal wins.
      CHECKS = {
        # Basic information is chosen in chargen, before it's locked.
        'base_info_open' => lambda { |char, _args|
          if char.is_approved? || char.chargen_locked || char.is_admin?
            Err.new(:only_in_chargen, 'pf2e.only_in_chargen')
          elsif char.pf2_baseinfo_locked
            Err.new(:info_locked, 'pf2e.cg_options_locked')
          elsif !Pf2e.in_chargen?(char)
            Err.new(:not_started, 'chargen.not_started')
          end
        },
        'in_chargen' => lambda { |char, _args|
          if char.chargen_locked || char.is_admin?
            Err.new(:only_in_chargen, 'pf2e.only_in_chargen')
          elsif !Pf2e.in_chargen?(char)
            Err.new(:not_started, 'chargen.not_started')
          end
        },
        'boosts_open' => lambda { |char, _args|
          Err.new(:abilities_locked, 'pf2e.cg_abilities_locked') if char.pf2_abilities_locked
        },
        'boosts_done' => lambda { |char, _args|
          Err.new(:abilities_not_locked, 'pf2e.lock_abil_first') unless char.pf2_abilities_locked
        },
        # Feats come once the skills are locked in, and wait while a feat's reopened skill is chosen.
        'skills_done' => lambda { |char, _args|
          Err.new(:skills_not_locked, 'pf2e.lock_skills_first') unless char.pf2_skills_locked
        },
        # A choice belongs to an open draft either side of approval, which is what Ledger.drafting? answers:
        # chargen before approval, or an advancement between `advance` and `advance/done`.
        'drafting' => lambda { |char, _args|
          next nil if Ledger.drafting?(char)

          if !char.is_approved? && !Pf2e.in_chargen?(char)
            Err.new(:not_started, 'chargen.not_started')
          else
            Err.new(:not_advancing, 'pf2e.not_advancing')
          end
        },
        # Spells are chosen in chargen, and a submitted application keeps its sheet as it is.
        'chargen_only' => lambda { |char, _args|
          if char.is_approved? || char.chargen_locked || char.is_admin?
            Err.new(:only_in_chargen, 'pf2e.only_in_chargen')
          elsif !Pf2e.in_chargen?(char)
            Err.new(:not_started, 'chargen.not_started')
          end
        },
        'info_done' => lambda { |char, _args|
          Err.new(:info_not_locked, 'pf2e.lock_info_first') unless char.pf2_baseinfo_locked
        },
        # A casting class's list belongs to that class. `innate` and `makeshift` aren't casting classes.
        'spell_class' => lambda { |char, args|
          correct = (char.pf2_base_info || {})['charclass']
          entered = InputFormatter.titlecase_arg(args['class'])
          casters = %w(prepared_casters spontaneous_casters).flat_map { |key| Array(Global.read_config('pf2e_magic', key)) }

          next nil unless correct && entered
          next nil unless casters.map(&:downcase).include?(entered.downcase)
          next nil if entered.casecmp?(correct)

          Err.new(:wrong_class, 'pf2emagic.cant_learn_wrong_class', 'wrong_class' => entered, 'correct_class' => correct)
        },
        # A cleric chooses their font in chargen, and a level whose magic grants a choice of font opens it again
        # during that level-up.
        'font_open' => lambda { |char, args|
          next nil if char.advancing && (char.pf2_to_assign || {})['divine font'].is_a?(Array)

          CHECKS['chargen_only'].call(char, args)
        },
        'familiar_field' => lambda { |_char, args|
          Err.new(:not_allowed, 'dispatcher.not_allowed') unless FAMILIAR_FIELDS.include?(args['field'].to_s.downcase)
        },
        'has_familiar' => lambda { |char, _args|
          Err.new(:no_familiar, 'pf2e.familiar_none_yours') unless Familiar.main_source(char)
        },
        'has_companion' => lambda { |char, _args|
          Err.new(:no_companion, 'pf2e.companion_none_yours') unless Companion.main(char)
        },
        # A level-up is for an approved character.
        'approved' => lambda { |char, _args|
          Err.new(:not_approved, 'pf2e.not_approved') unless char.is_approved?
        },
        'advancing' => lambda { |char, _args|
          Err.new(:not_advancing, 'pf2e.not_advancing') unless char.advancing
        },
        # A level's spell swap trades a spell in a repertoire, once a level.
        'repertoire_only' => lambda { |_char, args|
          Err.new(:repertoire_only, 'pf2e.swapspell_repertoire_only') unless args['type'].to_s.casecmp?('repertoire')
        },
        'swap_unused' => lambda { |char, _args|
          Err.new(:swap_limit, 'pf2e.swapspell_limit') if (char.pf2_advancement || {})['repertoire_swap']
        },
        # Whether they may open the next level. Being in an encounter and having a familiar staff haven't
        # approved are the parts only the live game can answer.
        'can_start' => lambda { |char, _args|
          Advancement::Plan.can_advance(CharState.of(char),
                                        'in_encounter' => PF2Encounter.in_active_encounter?(char),
                                        'familiar_waiting' => Familiar.awaiting_approval?(char))
        },
        'skills_open' => lambda { |char, _args|
          Err.new(:skills_locked, 'pf2e.cg_locked', 'cp' => 'skills') if char.pf2_skills_locked
        },
        # While a feat's reopened skill is being chosen, the skills picked during the skills stage stay
        # where they are: the checkpoint holds them as that stage left them.
        'skill_not_from_stage' => lambda { |char, args|
          next nil unless char.pf2_checkpoint == 'skills'

          assigned = Checkpoints.attrs_at(char, 'skills')['pf2_to_assign'] || {}
          skill = args['skill']
          chosen = Chargen::Skills::CHOICE_TYPES.any? { |key| assigned[key].is_a?(Hash) && assigned[key]['selected'] == skill }

          Err.new(:invalid_skill_change, 'pf2e.invalid_skill_change') if Array(assigned['open skills']).include?(skill) || chosen
        }
      }.freeze

      # What committing each stage sets up, once the stage machine has agreed it may be committed. Each
      # answers a failure message, or nil.
      STAGE_SETUP = {
        'info' => lambda { |char, notices| Pf2e.cg_lock_base_options(char, notices) },
        'abilities' => lambda { |char, _notices| Pf2eAbilities.cg_lock_abilities(char) },
        'skills' => lambda { |char, notices| Pf2eSkills.cg_lock_skills(char, notices) },
        'featskills' => lambda { |char, _notices| Pf2eSkills.cg_lock_featskills(char) }
      }.freeze

      SKILL_PICK = { :source_type => 'chargen', :source_ref => 'skill pick', :effective_level => 1 }.freeze
      LANGUAGE_PICK = { :source_type => 'chargen', :source_ref => 'language pick', :effective_level => 1 }.freeze

      # One row per pick, named by its CharacterService action.
      #
      #   needs   - the args the pick can't go without, refused as missing before anything else
      #   checks  - CHECKS rows, asked in order
      #   journal - whether the pick is a step of the draft, given the character; every pick is unless it says
      #   perform - for a pick that needs the live sheet as well as the draft, the whole pick: given the
      #             character and the args, it writes what it changes and answers the outcome. A row without
      #             one is a CharacterService action, saved through CharState.commit!.
      #   setup   - runs after the transformation and before it's saved; a failure stops the pick
      #   after   - runs once it's saved
      #   commit  - CharState.commit! options, or a lambda of the args answering them
      #   label   - the journal's words for the step: [ locale key, args ], from the args and, when the
      #             transformation went through, the state it left. A row that's never a step has none.
      ACTIONS = {
        'set_base_info' => {
          'checks' => %w(base_info_open),
          'label' => lambda { |args, state| ChargenStep.base_info_label(args, state) }
        },
        'set_boost' => {
          'checks' => %w(boosts_open in_chargen),
          # Scores and the class's key attribute are written straight to the character until the fold
          # owns them.
          'after' => lambda { |char, args|
            Pf2eAbilities.update_base_score(char, args['ability'])
            char.combat.update(key_abil: args['ability']) if args['type'] == 'charclass' && char.combat
          },
          'label' => lambda { |args, _state|
            [ 'pf2e.cg_step_boost', { 'source' => args['type'] == 'charclass' ? 'class' : args['type'], 'attribute' => args['ability'] } ]
          }
        },
        'train_skill' => {
          'checks' => %w(boosts_done in_chargen skills_open),
          'commit' => SKILL_PICK,
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_train_skill', { 'skill' => args['skill'] } ] }
        },
        'untrain_skill' => {
          'checks' => %w(boosts_done in_chargen skill_not_from_stage skills_open),
          'commit' => SKILL_PICK,
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_untrain_skill', { 'skill' => args['skill'] } ] }
        },
        'learn_language' => {
          'checks' => %w(boosts_done in_chargen),
          'commit' => LANGUAGE_PICK,
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_learn_language', { 'language' => args['language'] } ] }
        },
        'forget_language' => {
          'checks' => %w(boosts_done in_chargen),
          'commit' => LANGUAGE_PICK,
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_forget_language', { 'language' => args['language'] } ] }
        },
        'select_feat' => {
          'checks' => %w(in_chargen skills_done),
          'perform' => lambda { |char, args| ChargenFeatPicks.select_feat(char, args) },
          'label' => lambda { |args, state| ChargenStep.feat_label(args, state) }
        },
        'choose_option' => {
          'checks' => %w(drafting),
          'perform' => lambda { |char, args| ChargenFeatPicks.choose_option(char, args) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_choose_option', { 'choice' => state ? state['choice'] : args['option'], 'value' => state ? state['value'] : args['value'] } ]
          }
        },
        # A class feature's option during a level-up (`advance/option`).
        'advance_option' => {
          'checks' => %w(drafting),
          'label' => lambda { |args, state| ChargenStep.class_option_label(args, state) }
        },
        # `advance`: opens the next level's draft.
        'start_advancement' => {
          'checks' => %w(approved can_start),
          'journal' => NEVER,
          'perform' => lambda { |char, _args| AdvancePicks.start(char) }
        },
        'advance_raise' => {
          'checks' => %w(advancing),
          'label' => lambda { |args, state| ChargenStep.raise_label(args, state) }
        },
        'advance_language' => {
          'checks' => %w(advancing),
          'label' => lambda { |args, state|
            typed = args['language'].to_s
            held = state ? Array(state['advancement']['languages']).find { |name| name.to_s.casecmp?(typed) } : nil

            [ 'pf2e.cg_step_learn_language', { 'language' => held || typed } ]
          }
        },
        'select_advance_feat' => {
          'checks' => %w(advancing),
          'perform' => lambda { |char, args| AdvancePicks.select_feat(char, args) },
          'label' => lambda { |args, state| ChargenStep.feat_label(args, state) }
        },
        'retrain_feat' => {
          'checks' => %w(advancing),
          'perform' => lambda { |char, args| AdvancePicks.retrain(char, args) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_retrain_feat', state ? state.slice('old', 'new') : { 'old' => '', 'new' => args['feat'] } ]
          }
        },
        # `advance/spell`: a spell for a list, a signature spell, or an innate spell.
        'advance_spell' => {
          'needs' => %w(type rank spell),
          'checks' => %w(advancing),
          'perform' => lambda { |char, args| AdvanceSpellPicks.spell(char, args) },
          'label' => lambda { |args, state| ChargenStep.advance_spell_label(args, state) }
        },
        # `advance/swapspell`: the one repertoire spell a spontaneous caster may trade each level.
        'swap_spell' => {
          'needs' => %w(type rank old new),
          'checks' => %w(advancing repertoire_only swap_unused),
          'perform' => lambda { |char, args| AdvanceSpellPicks.swap(char, args) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_swap_spell', state ? state.slice('old', 'new') : { 'old' => args['old'], 'new' => args['new'] } ]
          }
        },
        # `advance/archetype`: what an archetype's Dedication left open.
        'advance_archetype' => {
          'needs' => %w(type value),
          'checks' => %w(advancing),
          'perform' => lambda { |char, args| AdvancePicks.archetype(char, args) },
          'label' => lambda { |args, state| ChargenStep.archetype_label(args, state) }
        },
        # `advance/reset`: throws the level's draft away, and with it every step it held. The advancing flag
        # isn't state a core writes, and leaving it set would strand the character mid-level. A familiar or
        # companion the level changed goes back as the level found it.
        'reset_advancement' => {
          'checks' => %w(advancing),
          'journal' => NEVER,
          'after' => lambda { |char, _args|
            found = DraftJournal.first_held(char, %w(pf2_familiar pf2_companions))
            DraftSnapshot.restore!(char, 'attrs' => found) unless found.empty?
            DraftJournal.clear!(char)
            char.update(:advancing => false)
          }
        },
        # `advance/done`: the level's commit boundary, which clears the journal.
        'finish_advancement' => {
          'checks' => %w(advancing),
          'journal' => NEVER,
          'perform' => lambda { |char, _args| AdvancePicks.finish(char) }
        },
        'learn_spell' => {
          'needs' => %w(class rank spell),
          'checks' => %w(info_done spell_class chargen_only),
          'perform' => lambda { |char, args| ChargenMagicPicks.learn_spell(char, args) },
          'label' => lambda { |args, state|
            next [ 'pf2e.cg_step_learn_spell', { 'spell' => args['spell'], 'list' => args['class'] } ] unless state
            next [ 'pf2e.cg_step_learn_spell', state.slice('spell', 'list') ] unless state['old']

            [ 'pf2e.cg_step_replace_spell', state.slice('spell', 'old', 'list') ]
          }
        },
        'learn_innate_spell' => {
          'needs' => %w(rank spell),
          'checks' => %w(info_done chargen_only),
          'perform' => lambda { |char, args| ChargenMagicPicks.learn_innate_spell(char, args) },
          'label' => lambda { |args, state|
            next [ 'pf2e.cg_step_replace_innate', state.slice('spell', 'old') ] if state && state['old']

            [ 'pf2e.cg_step_learn_innate', { 'spell' => state ? state['spell'] : args['spell'] } ]
          }
        },
        'choose_makeshift_spell' => {
          'needs' => %w(rank spell),
          'checks' => %w(info_done chargen_only),
          'perform' => lambda { |char, args| ChargenMagicPicks.choose_makeshift_spell(char, args) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_makeshift', { 'spell' => state ? state['spell'] : args['spell'], 'slot' => state ? state['slot'] : args['rank'] } ]
          }
        },
        'choose_divine_font' => {
          'needs' => %w(font),
          'checks' => %w(info_done font_open),
          # The font itself lives on the magic record, which isn't state a core writes.
          'after' => lambda { |char, args| char.magic&.update(:divine_font => args['font'].to_s.downcase) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_divine_font', { 'font' => Pf2e.pretty_string((state ? state['divine_font'] : args['font']).to_s) } ]
          }
        },
        'set_familiar_detail' => {
          'needs' => %w(field value),
          'checks' => %w(familiar_field has_familiar),
          'journal' => IN_A_DRAFT,
          'perform' => lambda { |char, args| ChargenCreaturePicks.set_familiar_detail(char, args) },
          'label' => lambda { |args, state|
            words = state ? state.slice('creature', 'field', 'value') : { 'creature' => 'familiar', 'field' => args['field'], 'value' => args['value'] }
            [ 'pf2e.cg_step_familiar_detail', words ]
          }
        },
        'choose_specific_familiar' => {
          'needs' => %w(name),
          'checks' => %w(has_familiar),
          'journal' => IN_A_DRAFT,
          'perform' => lambda { |char, args| ChargenCreaturePicks.choose_specific_familiar(char, args) },
          'label' => lambda { |args, state|
            next [ 'pf2e.cg_step_familiar_ordinary', {} ] if state && state['cleared']

            [ 'pf2e.cg_step_familiar_specific', { 'name' => state ? state['specific'] : args['name'] } ]
          }
        },
        'choose_pet_abilities' => {
          'needs' => %w(abilities),
          'checks' => %w(has_familiar),
          'journal' => IN_A_DRAFT,
          'perform' => lambda { |char, args| ChargenCreaturePicks.choose_pet_abilities(char, args) },
          'label' => lambda { |args, state| [ 'pf2e.cg_step_familiar_pet', { 'abilities' => state ? state['abilities'] : args['abilities'] } ] }
        },
        'make_familiar_choice' => {
          'needs' => %w(choice answer),
          'checks' => %w(has_familiar),
          'journal' => IN_A_DRAFT,
          'perform' => lambda { |char, args| ChargenCreaturePicks.make_familiar_choice(char, args) },
          'label' => lambda { |args, state|
            [ 'pf2e.cg_step_familiar_choice', state ? state.slice('answer', 'label') : { 'answer' => args['answer'], 'label' => args['choice'] } ]
          }
        },
        'name_companion' => {
          'needs' => %w(name),
          'checks' => %w(has_companion),
          'journal' => IN_A_DRAFT,
          'perform' => lambda { |char, args| ChargenCreaturePicks.name_companion(char, args) },
          'label' => lambda { |args, state| [ 'pf2e.cg_step_companion_name', { 'name' => state ? state['name'] : args['name'] } ] }
        },
        'commit_stage' => {
          'checks' => [],
          'setup' => lambda { |char, args, notices|
            stage = Chargen::Lifecycle.stage_for(args['stage'])
            failure = STAGE_SETUP[stage]&.call(char, notices)

            failure ? Err.new(:commit_failed, 'pf2e.cg_commit_failed', 'msg' => failure, 'option' => args['stage']) : nil
          },
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_commit', { 'stage' => ChargenStep.stage_words(args['stage']) } ] }
        },
        'restore_stage' => {
          'checks' => [],
          # The snapshot moves the character; the stage machine decides where that leaves them, so its
          # state is saved over the values the snapshot put back.
          'setup' => lambda { |char, args, _notices|
            Checkpoints.restore!(char, Chargen::Lifecycle.stage_for(args['checkpoint']))
            nil
          },
          'commit' => lambda { |args|
            { :source_type => 'chargen', :source_ref => "restore #{args['checkpoint']}", :effective_level => 1 }
          },
          'label' => lambda { |args, _state| [ 'pf2e.cg_step_restore', { 'stage' => ChargenStep.stage_words(args['checkpoint']) } ] }
        }
      }.freeze

      # The level-up's rows, which the chargen tab never sees.
      ADVANCEMENT = %w(advance_option start_advancement advance_raise advance_language select_advance_feat retrain_feat
                       advance_spell swap_spell advance_archetype reset_advancement finish_advancement).freeze

      # The picks the chargen tab may ask for. Wiping the whole sheet stays in the game, behind `cg/reset`'s
      # confirmation, so `reset_chargen` has no row at all.
      WEB = (ACTIONS.keys - ADVANCEMENT).freeze

      # The picks the Level Advancement tab may ask for: the level-up's rows, and the picks chargen and a level-up
      # make alike: a feat's or class feature's choice, a familiar's details, and an animal companion's name.
      ADVANCE_WEB = (ADVANCEMENT + %w(choose_option set_familiar_detail choose_specific_familiar choose_pet_abilities
                                      make_familiar_choice name_companion)).freeze

      def self.run(char, action, args = {})
        notices = ChargenNotices.new
        name = action.to_s
        row = ACTIONS[name]
        args = args || {}

        return Result.new(Err.new(:unknown_action, 'pf2e.unknown_action', 'action' => name), notices.to_a) unless row

        refused = missing(row, args) || refusal(char, row, args)
        return Result.new(refused, notices.to_a) if refused

        return Result.new(perform(char, name, row, args, notices), notices.to_a) unless journaled?(row, char)

        label = lambda { |done| ChargenStep.label(name, args, done) }
        outcome = DraftJournal.step!(char, label, described: true) { perform(char, name, row, args, notices) }

        Result.new(outcome, notices.to_a)
      end

      def self.journaled?(row, char)
        row['journal'] ? row['journal'].call(char) : true
      end

      # A value the pick needs that wasn't given. The commands' own syntax checks refuse these before the runner
      # sees them; the portal can send a blank one.
      def self.missing(row, args)
        Array(row['needs']).any? { |key| args[key].to_s.strip.empty? } ? Err.new(:missing, 'pf2e.cg_step_missing') : nil
      end

      def self.refusal(char, row, args)
        row['checks'].each do |check|
          refused = CHECKS.fetch(check).call(char, args)
          return refused if refused
        end

        nil
      end

      def self.perform(char, name, row, args, notices)
        return row['perform'].call(char, args) if row['perform']

        before = CharState.of(char)
        outcome = CharacterService.call(before, name.to_sym, args)

        return outcome if outcome.err?

        failure = row['setup']&.call(char, args, notices)
        return failure if failure

        CharState.commit!(char, before, outcome, **commit_options(row, args))
        row['after']&.call(char, args)

        outcome
      end

      def self.commit_options(row, args)
        options = row['commit']

        return {} unless options

        options.respond_to?(:call) ? options.call(args) : options
      end

      # Prints a result the way the commands always have: the commit's notices, then the refusal or the
      # transformation's messages.
      def self.emit!(client, result)
        result.notices.each { |entry| client.emit_ooc entry['text'] }

        return if CharState.emit_error!(client, result.outcome)

        CharState.emit_messages!(client, result.outcome)
      end

      # The journal's words for a step, such as "set your heritage to Forge".
      def self.label(name, args, outcome)
        state = outcome.respond_to?(:ok?) && outcome.ok? ? outcome.state : nil
        key, words = ACTIONS.fetch(name)['label'].call(args, state)

        t(key, **words.transform_keys(&:to_sym))
      end

      def self.base_info_label(args, state)
        element = Chargen::BaseInfo::ELEMENTS.keys.find { |e| e.include?(args['element'].to_s) }
        store = element ? Chargen::BaseInfo::ELEMENTS[element]['store'] : nil
        value = state && store ? state[store][element] : nil
        charclass = state ? state['base_info']['charclass'] : nil

        [ 'pf2e.cg_step_base_info', { 'element' => base_info_word(element || args['element'], charclass), 'value' => value.presence || args['value'] } ]
      end

      # The feature and the option it was set to, as the level's draft now holds it.
      def self.class_option_label(args, state)
        to_assign = state ? state['to_assign'] || {} : {}
        slot = Advancement::Options::SLOTS.find { |key| to_assign[key].is_a?(Hash) }
        feature = slot ? to_assign[slot].keys.find { |f| f.to_s.casecmp?(args['feature'].to_s) } : nil
        value = feature ? to_assign[slot][feature] : nil

        [ 'pf2e.cg_step_choose_option', { 'choice' => feature || args['feature'], 'value' => value.is_a?(String) ? value : args['value'] } ]
      end

      # A feat and the list it went in, calling a class feat a class feat.
      def self.feat_label(args, state)
        type = (state ? state['type'] : args['type']).to_s.downcase

        [ 'pf2e.cg_step_select_feat', { 'feat' => state ? state['feat'] : args['feat'], 'type' => type == 'charclass' ? 'class' : type } ]
      end

      # A level's spell and the list it went in, or the spell it replaced; a signature or innate spell as one.
      def self.advance_spell_label(args, state)
        return [ 'pf2e.cg_step_learn_spell', { 'spell' => args['spell'], 'list' => args['type'] } ] unless state

        case state['kind']
        when 'signature' then [ 'pf2e.cg_step_signature_spell', state.slice('spell') ]
        when 'innate'
          state['old'] ? [ 'pf2e.cg_step_replace_innate', state.slice('spell', 'old') ] : [ 'pf2e.cg_step_learn_innate', state.slice('spell') ]
        else
          state['old'] ? [ 'pf2e.cg_step_replace_spell', state.slice('spell', 'old', 'list') ] : [ 'pf2e.cg_step_learn_spell', state.slice('spell', 'list') ]
        end
      end

      ARCHETYPE_LABELS = {
        'specialty' => [ 'pf2e.cg_step_archetype_specialty', %w(value archetype) ],
        'specialtychoice' => [ 'pf2e.cg_step_archetype_specialty_choice', %w(value specialty) ],
        'key ability' => [ 'pf2e.cg_step_archetype_key_attribute', %w(value archetype) ],
        'deity' => [ 'pf2e.cg_step_archetype_deity', %w(value archetype) ],
        'sanctification' => [ 'pf2e.cg_step_archetype_sanctification', %w(value) ]
      }.freeze

      # The archetype pick and the value it settled, or what was typed when it didn't go through.
      def self.archetype_label(args, state)
        type = (state ? state['type'] : args['type']).to_s.downcase
        key, words = ARCHETYPE_LABELS[type]

        return [ 'pf2e.cg_step_choose_option', { 'choice' => type, 'value' => args['value'] } ] unless key && state

        [ key, state.slice(*words) ]
      end

      # A level's attribute boosts, named as the character's own attributes, or the skill its increase raised,
      # as the draft now holds it.
      def self.raise_label(args, state)
        type = args['type'].to_s.downcase
        typed = args['value'].to_s

        if type == 'attributes'
          named = typed.split(/[\s,]+/).reject(&:empty?).map do |word|
            Array(state && state['abilities']).find { |name| name.to_s.casecmp?(word) } || word
          end

          return [ 'pf2e.cg_step_raise_attributes', { 'attributes' => named.to_sentence } ]
        end

        slot = (Advancement::Raises::TYPES[type] || {})['slot']
        held = state && slot ? Array(state['advancement'][slot]).find { |name| name.to_s.casecmp?(typed) } : nil

        [ 'pf2e.cg_step_raise_skill', { 'skill' => held || typed } ]
      end

      # What a player calls a piece of basic information. A specialty goes by its class's own word for it,
      # such as a druid's order.
      def self.base_info_word(element, charclass)
        specialty = ((Global.read_config('pf2e', 'subclass_names') || {})[charclass.to_s] || 'specialty').downcase

        case element.to_s
        when 'charclass' then 'class'
        when 'specialize' then specialty
        when 'specialize_info' then "#{specialty} option"
        else element.to_s
        end
      end

      # A stage as a player would say it, for the word they type after `commit` or `cg/restore`.
      def self.stage_words(typed)
        stage = Chargen::Lifecycle.stage_for(typed)

        stage ? t("pf2e.cg_step_stage_#{stage}") : typed.to_s
      end
    end
  end
end
