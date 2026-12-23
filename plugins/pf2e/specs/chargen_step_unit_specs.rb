require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The runner's tables, its checks, and the words its journal steps are given, with no database.
    describe ChargenStep do

      before(:each) do
        allow(Global).to receive(:read_config).and_call_original
        allow(Global).to receive(:read_config).with('pf2e', 'subclass_names').and_return('Druid' => 'Order')
      end

      def locale
        @locale ||= YAML.load_file('plugins/pf2e/locales/locale_en.yml')['en']['pf2e']
      end

      def char(**attrs)
        defaults = { :is_approved? => false, :chargen_locked => false, :is_admin? => false, :chargen_stage => 4,
                     :pf2_baseinfo_locked => false, :pf2_abilities_locked => false, :pf2_skills_locked => false,
                     :pf2_checkpoint => 'start' }
        double('Character', **defaults.merge(attrs))
      end

      def check(name, who, args = {})
        ChargenStep::CHECKS.fetch(name).call(who, args)
      end

      describe "the table" do
        it "should name a CharacterService action in every row that doesn't carry out its own pick" do
          ChargenStep::ACTIONS.each do |name, row|
            next if row['perform']

            expect(CharacterService::ACTIONS).to have_key(name.to_sym), name
          end
        end

        it "should carry out a feat and a feat choice itself, needing the live sheet" do
          expect(ChargenStep::ACTIONS['select_feat']['perform']).to respond_to(:call)
          expect(ChargenStep::ACTIONS['choose_option']['perform']).to respond_to(:call)
        end

        it "should name only checks that exist" do
          ChargenStep::ACTIONS.each do |name, row|
            row['checks'].each { |found| expect(ChargenStep::CHECKS).to have_key(found), "#{name}: #{found}" }
          end
        end

        it "should give every row a label whose words are in the locale" do
          ChargenStep::ACTIONS.each do |name, row|
            next unless row['label']

            key, _words = row['label'].call({ 'element' => 'ancestry', 'stage' => 'info', 'checkpoint' => 'info' }, nil)
            expect(locale).to have_key(key.sub('pf2e.', '')), name
          end
        end

        it "should leave a label off only a row that's never a step of the draft" do
          unlabelled = ChargenStep::ACTIONS.reject { |_name, row| row['label'] }

          expect(unlabelled.keys).to contain_exactly('start_advancement', 'reset_advancement', 'finish_advancement')
          unlabelled.each_value { |row| expect(ChargenStep.journaled?(row, char(:is_approved? => true))).to be false }
        end

        describe "a level-up" do
          it "should run raises, languages, and a reset as CharacterService actions" do
            %w(advance_raise advance_language reset_advancement).each do |name|
              expect(ChargenStep::ACTIONS[name]['perform']).to be_nil, name
              expect(CharacterService::ACTIONS).to have_key(name.to_sym), name
            end
          end

          it "should carry out a start, a feat, a retrain, a spell, a swap, an archetype pick, and a finish itself, needing the live sheet" do
            %w(start_advancement select_advance_feat retrain_feat advance_spell swap_spell advance_archetype finish_advancement).each do |name|
              expect(ChargenStep::ACTIONS[name]['perform']).to respond_to(:call), name
            end
          end

          it "should ask an approved character's start whether they may, and every pick whether they're advancing" do
            expect(ChargenStep::ACTIONS['start_advancement']['checks']).to eq %w(approved can_start)

            %w(advance_raise advance_language select_advance_feat retrain_feat advance_spell advance_archetype reset_advancement
               finish_advancement).each do |name|
              expect(ChargenStep::ACTIONS[name]['checks']).to eq(%w(advancing)), name
            end
          end

          it "should ask a swap whether they're advancing, then about the list, then whether they've swapped" do
            expect(ChargenStep::ACTIONS['swap_spell']['checks']).to eq %w(advancing repertoire_only swap_unused)
          end

          it "should need a spell's list, rank, and name, a swap's two spells, and an archetype pick's value" do
            expect(ChargenStep::ACTIONS['advance_spell']['needs']).to eq %w(type rank spell)
            expect(ChargenStep::ACTIONS['swap_spell']['needs']).to eq %w(type rank old new)
            expect(ChargenStep::ACTIONS['advance_archetype']['needs']).to eq %w(type value)
          end

          it "should keep every level-up row off the chargen tab" do
            expect(ChargenStep::ADVANCEMENT).to contain_exactly('advance_option', 'start_advancement', 'advance_raise', 'advance_language',
                                                                'select_advance_feat', 'retrain_feat', 'advance_spell', 'swap_spell',
                                                                'advance_archetype', 'reset_advancement', 'finish_advancement')
            ChargenStep::ADVANCEMENT.each { |name| expect(ChargenStep::ACTIONS).to have_key(name) }
            expect(ChargenStep::WEB).to eq ChargenStep::ACTIONS.keys - ChargenStep::ADVANCEMENT
          end

          it "should offer the Level Advancement tab the level's rows, a choice, and the familiar's and companion's picks" do
            expect(ChargenStep::ADVANCE_WEB).to contain_exactly(*ChargenStep::ADVANCEMENT, 'choose_option', 'set_familiar_detail',
                                                                'choose_specific_familiar', 'choose_pet_abilities', 'make_familiar_choice',
                                                                'name_companion')
          end

          it "should have the words for a raise, a retrain, a signature spell, a swap, and each archetype pick in the locale" do
            %w(cg_step_raise_attributes cg_step_raise_skill cg_step_retrain_feat cg_step_signature_spell cg_step_swap_spell
               cg_step_archetype_specialty cg_step_archetype_specialty_choice cg_step_archetype_key_attribute cg_step_archetype_deity
               cg_step_archetype_sanctification).each { |key| expect(locale).to have_key(key) }
          end

          it "should not record a start, a reset, or a finish as a step" do
            %w(start_advancement reset_advancement finish_advancement).each do |name|
              expect(ChargenStep.journaled?(ChargenStep::ACTIONS[name], char(:is_approved? => true))).to be(false), name
            end
          end
        end

        it "should have words for every stage a commit or restore can name" do
          Chargen::Lifecycle::CHECKPOINTS.reject { |stage| stage == 'start' }.each do |stage|
            expect(locale).to have_key("cg_step_stage_#{stage}"), stage
          end
        end

        it "should keep a level-up's class option off the portal" do
          expect(ChargenStep::ACTIONS).to have_key 'advance_option'
          expect(ChargenStep::WEB).to_not include 'advance_option'
          expect(ChargenStep::WEB).to include 'select_feat', 'choose_option'
        end

        it "should carry out spells, the familiar's picks, and the companion's name itself" do
          %w(learn_spell learn_innate_spell choose_makeshift_spell set_familiar_detail choose_specific_familiar
             choose_pet_abilities make_familiar_choice name_companion).each do |name|
            expect(ChargenStep::ACTIONS[name]['perform']).to respond_to(:call), name
          end
        end

        it "should record a familiar's or companion's pick as a step before approval and during a level, and not otherwise" do
          %w(set_familiar_detail choose_specific_familiar choose_pet_abilities make_familiar_choice name_companion).each do |name|
            row = ChargenStep::ACTIONS[name]

            expect(ChargenStep.journaled?(row, char(:advancing => false))).to be(true), name
            expect(ChargenStep.journaled?(row, char(:is_approved? => true, :advancing => true))).to be(true), name
            expect(ChargenStep.journaled?(row, char(:is_approved? => true, :advancing => false))).to be(false), name
          end

          expect(ChargenStep.journaled?(ChargenStep::ACTIONS['learn_spell'], char(:is_approved? => true))).to be true
        end

        it "should offer the portal every magic, familiar, and companion pick" do
          expect(ChargenStep::WEB).to include 'learn_spell', 'learn_innate_spell', 'choose_makeshift_spell', 'choose_divine_font',
                                              'set_familiar_detail', 'choose_specific_familiar', 'choose_pet_abilities',
                                              'make_familiar_choice', 'name_companion'
        end

        it "should keep a full reset off the portal" do
          expect(ChargenStep::WEB).to_not include 'reset_chargen'
          expect(ChargenStep::ACTIONS).to_not have_key 'reset_chargen'
        end

        it "should refuse a pick it has no row for, before reading the character" do
          result = ChargenStep.run(double('Character'), 'reset_chargen')

          expect(result.outcome.code).to eq :unknown_action
          expect(result.notices).to eq []
        end
      end

      describe "the checks" do
        it "should say an approved character is out of chargen before saying their information is locked" do
          expect(check('base_info_open', char(:is_approved? => true, :pf2_baseinfo_locked => true)).code).to eq :only_in_chargen
        end

        it "should refuse basic information once it's locked" do
          expect(check('base_info_open', char(:pf2_baseinfo_locked => true)).key).to eq 'pf2e.cg_options_locked'
        end

        it "should refuse a character who hasn't started chargen" do
          expect(check('in_chargen', char(:chargen_stage => nil)).key).to eq 'chargen.not_started'
        end

        it "should let a character in chargen through" do
          expect(check('in_chargen', char)).to be_nil
          expect(check('base_info_open', char)).to be_nil
        end

        it "should hold boosts open until the attributes are locked, and skills shut until then" do
          expect(check('boosts_open', char)).to be_nil
          expect(check('boosts_done', char).key).to eq 'pf2e.lock_abil_first'
          expect(check('boosts_open', char(:pf2_abilities_locked => true)).key).to eq 'pf2e.cg_abilities_locked'
        end

        it "should name the skills when they're locked" do
          refused = check('skills_open', char(:pf2_skills_locked => true))

          expect(refused.key).to eq 'pf2e.cg_locked'
          expect(refused.args).to eq('cp' => 'skills')
        end

        it "should hold feats back until the skills are locked in" do
          expect(check('skills_done', char).key).to eq 'pf2e.lock_skills_first'
          expect(check('skills_done', char(:pf2_skills_locked => true))).to be_nil
        end

        describe "a choice" do
          it "should go through while a draft is open, either side of approval" do
            allow(Ledger).to receive(:drafting?).and_return(true)

            expect(check('drafting', char(:is_approved? => true))).to be_nil
          end

          it "should say chargen hasn't started for a character who isn't approved" do
            allow(Ledger).to receive(:drafting?).and_return(false)

            expect(check('drafting', char(:chargen_stage => nil)).key).to eq 'chargen.not_started'
          end

          it "should say an approved character isn't advancing" do
            allow(Ledger).to receive(:drafting?).and_return(false)

            expect(check('drafting', char(:is_approved? => true)).key).to eq 'pf2e.not_advancing'
          end
        end

        describe "a skill picked during the skills stage" do
          before(:each) do
            assigned = { 'open skills' => [ 'Arcana' ], 'class skill choice' => { 'options' => [ 'Nature' ], 'selected' => 'Nature' } }
            allow(Checkpoints).to receive(:attrs_at).and_return('pf2_to_assign' => assigned)
          end

          it "should stay put while a reopened skill is chosen" do
            feats_stage = char(:pf2_checkpoint => 'skills')

            expect(check('skill_not_from_stage', feats_stage, 'skill' => 'Arcana').code).to eq :invalid_skill_change
            expect(check('skill_not_from_stage', feats_stage, 'skill' => 'Nature').code).to eq :invalid_skill_change
            expect(check('skill_not_from_stage', feats_stage, 'skill' => 'Stealth')).to be_nil
          end

          it "should not apply before the skills are committed" do
            expect(check('skill_not_from_stage', char(:pf2_checkpoint => 'abilities'), 'skill' => 'Arcana')).to be_nil
          end
        end

        describe "a spell" do
          it "should say an approved character is out of chargen" do
            expect(check('chargen_only', char(:is_approved? => true)).key).to eq 'pf2e.only_in_chargen'
            expect(check('chargen_only', char(:chargen_locked => true)).key).to eq 'pf2e.only_in_chargen'
            expect(check('chargen_only', char(:chargen_stage => nil)).key).to eq 'chargen.not_started'
            expect(check('chargen_only', char)).to be_nil
          end

          it "should wait for the basic information to be locked in" do
            expect(check('info_done', char).key).to eq 'pf2e.lock_info_first'
            expect(check('info_done', char(:pf2_baseinfo_locked => true))).to be_nil
          end

          it "should refuse another casting class's list, naming both" do
            allow(Global).to receive(:read_config).with('pf2e_magic', 'prepared_casters').and_return([ 'Witch' ])
            allow(Global).to receive(:read_config).with('pf2e_magic', 'spontaneous_casters').and_return([ 'Sorcerer' ])
            who = char(:pf2_base_info => { 'charclass' => 'Witch' })
            refused = check('spell_class', who, 'class' => 'sorcerer')

            expect(refused.key).to eq 'pf2emagic.cant_learn_wrong_class'
            expect(refused.args).to eq('wrong_class' => 'Sorcerer', 'correct_class' => 'Witch')
            expect(check('spell_class', who, 'class' => 'witch')).to be_nil
            expect(check('spell_class', who, 'class' => 'innate')).to be_nil
          end
        end

        describe "a divine font" do
          it "should go through during a level-up that owes one" do
            who = char(:is_approved? => true, :advancing => true, :pf2_to_assign => { 'divine font' => %w{heal harm} })

            expect(check('font_open', who)).to be_nil
          end

          it "should otherwise be chosen in chargen" do
            who = char(:is_approved? => true, :advancing => false, :pf2_to_assign => {})

            expect(check('font_open', who).key).to eq 'pf2e.only_in_chargen'
          end
        end

        describe "a level-up" do
          it "should refuse a start before approval" do
            expect(check('approved', char).key).to eq 'pf2e.not_approved'
            expect(check('approved', char(:is_approved? => true))).to be_nil
          end

          it "should refuse a pick while the character isn't advancing" do
            expect(check('advancing', char(:advancing => false)).key).to eq 'pf2e.not_advancing'
            expect(check('advancing', char(:advancing => true))).to be_nil
          end

          it "should swap only in a repertoire" do
            expect(check('repertoire_only', char, 'type' => 'spellbook').key).to eq 'pf2e.swapspell_repertoire_only'
            expect(check('repertoire_only', char, 'type' => 'Repertoire')).to be_nil
          end

          it "should swap once a level" do
            expect(check('swap_unused', char(:pf2_advancement => { 'repertoire_swap' => { 'old' => 'Alarm' } })).key).to eq 'pf2e.swapspell_limit'
            expect(check('swap_unused', char(:pf2_advancement => {}))).to be_nil
            expect(check('swap_unused', char(:pf2_advancement => nil))).to be_nil
          end
        end

        it "should refuse a familiar detail that isn't a name, species, or form" do
          expect(check('familiar_field', char, 'field' => 'colour').key).to eq 'dispatcher.not_allowed'
          expect(check('familiar_field', char, 'field' => 'species')).to be_nil
        end

        it "should ask for each value a pick needs before reading the character" do
          result = ChargenStep.run(double('Character'), 'learn_spell', 'class' => 'witch', 'rank' => '1', 'spell' => ' ')

          expect(result.outcome.key).to eq 'pf2e.cg_step_missing'
          expect(ChargenStep.run(double('Character'), 'name_companion', {}).outcome.key).to eq 'pf2e.cg_step_missing'
        end
      end

      describe "the journal's words" do
        def state(base = {})
          { 'base_info' => { 'charclass' => 'Druid' }.merge(base), 'faith' => {} }
        end

        it "should name the value the pick resolved to" do
          words = ChargenStep.base_info_label({ 'element' => 'heritage', 'value' => 'forge' }, state('heritage' => 'Forge'))

          expect(words).to eq [ 'pf2e.cg_step_base_info', { 'element' => 'heritage', 'value' => 'Forge' } ]
        end

        it "should call a specialty by its class's word for it" do
          words = ChargenStep.base_info_label({ 'element' => 'specialize', 'value' => 'Animal' }, state('specialize' => 'Animal'))

          expect(words.last['element']).to eq 'order'
          expect(ChargenStep.base_info_word('specialize_info', 'Druid')).to eq 'order option'
        end

        it "should call a class a class" do
          expect(ChargenStep.base_info_word('charclass', 'Druid')).to eq 'class'
        end

        it "should fall back to what was typed when the pick didn't go through" do
          words = ChargenStep.base_info_label({ 'element' => 'deity', 'value' => 'Althea' }, nil)

          expect(words.last).to eq('element' => 'deity', 'value' => 'Althea')
        end

        it "should name a feat and the list it went in, calling a class feat a class feat" do
          key, words = ChargenStep::ACTIONS['select_feat']['label'].call({ 'type' => 'charclass', 'feat' => 'animal companion' },
                                                                          { 'feat' => 'Animal Companion', 'type' => 'charclass' })

          expect(key).to eq 'pf2e.cg_step_select_feat'
          expect(words).to eq('feat' => 'Animal Companion', 'type' => 'class')
        end

        it "should name a choice and the option it resolved to" do
          key, words = ChargenStep::ACTIONS['choose_option']['label'].call({ 'option' => 'animal companion', 'value' => 'wolf' },
                                                                            { 'choice' => 'Animal Companion', 'value' => 'Wolf' })

          expect(key).to eq 'pf2e.cg_step_choose_option'
          expect(words).to eq('choice' => 'Animal Companion', 'value' => 'Wolf')
        end

        it "should name a choice by what was typed when it didn't go through" do
          _key, words = ChargenStep::ACTIONS['choose_option']['label'].call({ 'option' => 'Voice of Nature', 'value' => 'Animal Empathy' }, nil)

          expect(words).to eq('choice' => 'Voice of Nature', 'value' => 'Animal Empathy')
        end

        it "should name a spell and the list it went in, or the spell it replaced" do
          row = ChargenStep::ACTIONS['learn_spell']

          expect(row['label'].call({ 'spell' => 'daze' }, { 'spell' => 'Daze', 'list' => 'spellbook' }))
            .to eq [ 'pf2e.cg_step_learn_spell', { 'spell' => 'Daze', 'list' => 'spellbook' } ]
          expect(row['label'].call({}, { 'spell' => 'Fear', 'old' => 'Command', 'list' => 'repertoire' }))
            .to eq [ 'pf2e.cg_step_replace_spell', { 'spell' => 'Fear', 'old' => 'Command', 'list' => 'repertoire' } ]
        end

        it "should name a familiar's detail by what the creature is" do
          _key, words = ChargenStep::ACTIONS['set_familiar_detail']['label'].call({ 'field' => 'name', 'value' => 'Pip' },
                                                                                   { 'creature' => 'pet', 'field' => 'name', 'value' => 'Pip' })

          expect(words).to eq('creature' => 'pet', 'field' => 'name', 'value' => 'Pip')
        end

        it "should name a class boost as one" do
          _key, words = ChargenStep::ACTIONS['set_boost']['label'].call({ 'type' => 'charclass', 'ability' => 'Wisdom' }, nil)

          expect(words).to eq('source' => 'class', 'attribute' => 'Wisdom')
        end

        describe "a level-up" do
          def raised(advancement = {})
            { 'abilities' => %w(Strength Dexterity Constitution Intelligence Wisdom Charisma), 'advancement' => advancement }
          end

          it "should name the attributes a level's boosts raised, as a sentence" do
            key, words = ChargenStep::ACTIONS['advance_raise']['label'].call(
              { 'type' => 'attributes', 'value' => 'strength dexterity constitution intelligence' }, raised)

            expect(key).to eq 'pf2e.cg_step_raise_attributes'
            expect(words).to eq('attributes' => 'Strength, Dexterity, Constitution, and Intelligence')
          end

          it "should name the skill a level's increase raised" do
            label = ChargenStep::ACTIONS['advance_raise']['label']

            expect(label.call({ 'type' => 'skill', 'value' => 'athletics' }, raised('raise skill' => [ 'Athletics' ])))
              .to eq [ 'pf2e.cg_step_raise_skill', { 'skill' => 'Athletics' } ]
            expect(label.call({ 'type' => 'skill choice', 'value' => 'warfare lore' }, raised('raise skill choice' => 'Warfare Lore')))
              .to eq [ 'pf2e.cg_step_raise_skill', { 'skill' => 'Warfare Lore' } ]
          end

          it "should name a level's language as the draft holds it" do
            expect(ChargenStep::ACTIONS['advance_language']['label'].call({ 'language' => 'kamin' }, raised('languages' => [ 'Kamin' ])))
              .to eq [ 'pf2e.cg_step_learn_language', { 'language' => 'Kamin' } ]
          end

          it "should name a level's feat and the list it went in" do
            expect(ChargenStep::ACTIONS['select_advance_feat']['label'].call({ 'type' => 'charclass', 'feat' => 'barbarian dedication' },
                                                                             { 'feat' => 'Barbarian Dedication', 'type' => 'charclass' }))
              .to eq [ 'pf2e.cg_step_select_feat', { 'feat' => 'Barbarian Dedication', 'type' => 'class' } ]
          end

          it "should name the feat retrained and the one that replaced it" do
            expect(ChargenStep::ACTIONS['retrain_feat']['label'].call({ 'feat' => 'reach spell' }, { 'old' => 'Familiar', 'new' => 'Reach Spell' }))
              .to eq [ 'pf2e.cg_step_retrain_feat', { 'old' => 'Familiar', 'new' => 'Reach Spell' } ]
          end

          it "should name a level's spell and the list it went in, or the spell it replaced" do
            label = ChargenStep::ACTIONS['advance_spell']['label']

            expect(label.call({ 'type' => 'repertoire', 'spell' => 'fear' }, { 'kind' => 'spell', 'spell' => 'Fear', 'list' => 'repertoire' }))
              .to eq [ 'pf2e.cg_step_learn_spell', { 'spell' => 'Fear', 'list' => 'repertoire' } ]
            expect(label.call({}, { 'kind' => 'spell', 'spell' => 'Fear', 'old' => 'Alarm', 'list' => 'Sorcerer Archetype repertoire' }))
              .to eq [ 'pf2e.cg_step_replace_spell', { 'spell' => 'Fear', 'old' => 'Alarm', 'list' => 'Sorcerer Archetype repertoire' } ]
          end

          it "should name a signature spell and an innate spell as what they are" do
            label = ChargenStep::ACTIONS['advance_spell']['label']

            expect(label.call({}, { 'kind' => 'signature', 'spell' => 'Haste' })).to eq [ 'pf2e.cg_step_signature_spell', { 'spell' => 'Haste' } ]
            expect(label.call({}, { 'kind' => 'innate', 'spell' => 'Daze' })).to eq [ 'pf2e.cg_step_learn_innate', { 'spell' => 'Daze' } ]
            expect(label.call({}, { 'kind' => 'innate', 'spell' => 'Daze', 'old' => 'Shield' }))
              .to eq [ 'pf2e.cg_step_replace_innate', { 'spell' => 'Daze', 'old' => 'Shield' } ]
          end

          it "should name a spell by what was typed when the pick didn't go through" do
            expect(ChargenStep::ACTIONS['advance_spell']['label'].call({ 'type' => 'spellbook', 'spell' => 'Fear' }, nil))
              .to eq [ 'pf2e.cg_step_learn_spell', { 'spell' => 'Fear', 'list' => 'spellbook' } ]
          end

          it "should name both spells of a swap" do
            expect(ChargenStep::ACTIONS['swap_spell']['label'].call({}, { 'old' => 'Alarm', 'new' => 'Fear' }))
              .to eq [ 'pf2e.cg_step_swap_spell', { 'old' => 'Alarm', 'new' => 'Fear' } ]
          end

          it "should name each archetype pick and the value it resolved to" do
            label = ChargenStep::ACTIONS['advance_archetype']['label']
            state = { 'archetype' => 'Champion Archetype', 'specialty' => 'Animal' }

            { 'specialty' => [ 'pf2e.cg_step_archetype_specialty', { 'value' => 'Redeemer', 'archetype' => 'Champion Archetype' } ],
              'specialtychoice' => [ 'pf2e.cg_step_archetype_specialty_choice', { 'value' => 'Redeemer', 'specialty' => 'Animal' } ],
              'key ability' => [ 'pf2e.cg_step_archetype_key_attribute', { 'value' => 'Redeemer', 'archetype' => 'Champion Archetype' } ],
              'deity' => [ 'pf2e.cg_step_archetype_deity', { 'value' => 'Redeemer', 'archetype' => 'Champion Archetype' } ],
              'sanctification' => [ 'pf2e.cg_step_archetype_sanctification', { 'value' => 'Redeemer' } ] }.each do |type, expected|
              expect(label.call({ 'type' => type, 'value' => 'redeemer' }, state.merge('type' => type, 'value' => 'Redeemer'))).to eq(expected), type
            end
          end
        end
      end

      # A finished level says more than successes and asides: a plain line, and a failure that doesn't stop it.
      describe "an outcome's kinds of line" do
        it "should carry plain and failure lines in order, and an Err should ignore them" do
          outcome = Ok.new(:state => {}).with_plain('pf2e.cg_step_text', 'text' => 'one').with_failure('pf2e.cg_step_text', 'text' => 'two')

          expect(outcome.messages.map { |message| message['type'] }).to eq %w(plain failure)
          expect(Err.new(:no).with_plain('pf2e.cg_step_text').with_failure('pf2e.cg_step_text')).to be_err
        end

        it "should print each kind of line the way a command always has" do
          client = double('Client')
          outcome = Ok.new(:state => {}).with_message('pf2e.cg_step_text', 'text' => 'a').with_ooc('pf2e.cg_step_text', 'text' => 'b')
                      .with_plain('pf2e.cg_step_text', 'text' => 'c').with_failure('pf2e.cg_step_text', 'text' => 'd')

          expect(client).to receive(:emit_success).with('a').ordered
          expect(client).to receive(:emit_ooc).with('b').ordered
          expect(client).to receive(:emit).with('c').ordered
          expect(client).to receive(:emit_failure).with('d').ordered

          CharState.emit_messages!(client, outcome)
        end
      end

      describe ChargenNotices do
        it "should keep each entry's kind, in order" do
          notices = ChargenNotices.new.progress('Setting up...').notice('No skills.').choices('Pick one.', [ 'Voice of Nature' ])
          notices.concat([ 'You gain a feat.' ])

          expect(notices.to_a.map { |entry| entry['kind'] }).to eq %w(progress notice choices notice)
          expect(notices.to_a[2]['options']).to eq [ 'Voice of Nature' ]
          expect(notices.texts.last).to eq 'You gain a feat.'
        end
      end
    end
  end
end
