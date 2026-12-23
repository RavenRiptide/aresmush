require "plugin_test_loader"
require_relative "support/feat_matrix"

module AresMUSH
  module Pf2e

    # The pieces of the Level Advancement tab's controls that need no database: what each kind of pick offers,
    # asked of the rule that judges it, which picks the tab may ask for, and the tab's words.
    describe "the Level Advancement tab's controls" do
      include FeatMatrix

      ADVANCE_SCORES = { 'Strength' => 18, 'Dexterity' => 12, 'Constitution' => 14, 'Intelligence' => 10, 'Wisdom' => 12,
                         'Charisma' => 19 }.freeze

      def locale
        @locale ||= YAML.load_file(File.join(__dir__, '..', 'locales', 'locale_en.yml'))['en']['pf2e']
      end

      def advance_config
        ConfigView.fixture(
          'pf2e' => {
            'prof_progression' => %w(untrained trained expert master legendary),
            'min_level_for_prof' => [ 1, 1, 3, 7, 15 ],
            'can_select_language' => %w(common uncommon)
          },
          'pf2e_skills' => { 'Acrobatics' => {}, 'Arcana' => {}, 'Stealth' => {}, 'Secret' => { 'hidden' => true }, 'Khazadi Lore' => {} },
          'pf2e_languages' => { 'common' => { 'Kamin' => '', 'Silya' => '' }, 'uncommon' => { 'Orcish' => '' }, 'rare' => { 'Old' => '' } }
        )
      end

      def advance_state(to_assign, level: 4, skills: {}, advancement: {}, saves: {}, languages: [])
        CharState.build({ 'to_assign' => to_assign, 'advancement' => advancement, 'level' => level, 'saves' => saves,
                          'abilities' => ADVANCE_SCORES.keys, 'ability_scores' => ADVANCE_SCORES },
                        :sheet => { 'skills' => skills, 'lores' => {}, 'languages' => languages }, :config => advance_config)
      end

      describe "the picks the tab may ask for" do
        it "should be the level-up's rows and the choices both tabs make" do
          expect(ChargenStep::ADVANCE_WEB).to contain_exactly('start_advancement', 'advance_raise', 'advance_language', 'select_advance_feat',
                                                              'retrain_feat', 'advance_option', 'advance_spell', 'swap_spell',
                                                              'advance_archetype', 'choose_option', 'set_familiar_detail',
                                                              'choose_specific_familiar', 'choose_pet_abilities', 'make_familiar_choice',
                                                              'name_companion', 'reset_advancement', 'finish_advancement')
        end

        it "should share only the choices and the creatures' picks with the chargen tab" do
          expect(ChargenStep::ADVANCE_WEB & ChargenStep::WEB)
            .to contain_exactly('choose_option', 'set_familiar_detail', 'choose_specific_familiar', 'choose_pet_abilities',
                                'make_familiar_choice', 'name_companion')
        end

        it "should have a control for every kind of pick a level opens, but a feat's grants" do
          kinds = Advancement::Outstanding::ALL.map { |row| row['kind'] }

          expect(kinds - AdvanceControls::CONTROLS.keys).to eq [ 'grants' ]
        end
      end

      describe "skill increases" do
        before(:each) do
          allow(Global).to receive(:read_config).and_call_original
          allow(Global).to receive(:read_config).with('pf2e_skills').and_return(advance_config.read('pf2e_skills'))
        end

        def offered(state, type = 'skill')
          Advancement::Raises.candidates(state, type)
        end

        it "should offer each skill with the rank it goes from and to, marking a lore" do
          expect(offered(advance_state({ 'raise skill' => [ 'open' ] }, :skills => { 'Acrobatics' => 'trained' })))
            .to eq [ { 'name' => 'Acrobatics', 'from' => 'trained', 'to' => 'expert', 'lore' => false },
                     { 'name' => 'Arcana', 'from' => 'untrained', 'to' => 'trained', 'lore' => false },
                     { 'name' => 'Khazadi Lore', 'from' => 'untrained', 'to' => 'trained', 'lore' => true },
                     { 'name' => 'Stealth', 'from' => 'untrained', 'to' => 'trained', 'lore' => false } ]
        end

        it "should say how to find a lore only when there's an untrained one to find" do
          free = advance_state({ 'raise skill' => [ 'open' ] })
          named = advance_state({ 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] })

          expect(AdvanceControls.skill_increases(free, [ 'line' ]).first[:lore_hint])
            .to eq "To increase a lore you aren't trained in, search for its name."
          expect(AdvanceControls.skills(named, 'skill choice', 'line')[:lore_hint]).to be_nil
        end

        it "should leave out a rank the level is too low for, and a skill that can't go higher" do
          state = advance_state({ 'raise skill' => [ 'open' ] }, :skills => { 'Acrobatics' => 'expert', 'Arcana' => 'legendary' })

          expect(offered(state).map { |one| one['name'] }).to eq [ 'Khazadi Lore', 'Stealth' ]
        end

        it "should offer only untrained skills for training in one" do
          state = advance_state({ 'raise skill' => [ 'open untrained' ] }, :skills => { 'Acrobatics' => 'trained' })

          expect(offered(state).map { |one| one['name'] }).to eq [ 'Arcana', 'Khazadi Lore', 'Stealth' ]
        end

        it "should list a free increase and training in a skill apart" do
          state = advance_state({ 'raise skill' => [ 'open', 'open untrained', 'open lore untrained' ] }, :skills => { 'Acrobatics' => 'trained' })
          free, training = AdvanceControls.skill_increases(state, [ 'increase', 'training' ])

          expect(free).to include(slot: 'free', type: 'skill', line: 'increase', count: 1,
                                  hint: "This list shows only the skills you can increase at this level.",
                                  lore_hint: "To increase a lore you aren't trained in, search for its name.")
          expect(free[:candidates].map { |one| one['name'] }).to eq [ 'Acrobatics', 'Arcana', 'Khazadi Lore', 'Stealth' ]
          expect(training).to include(slot: 'untrained', type: 'skill', line: 'training', count: 2,
                                      hint: "This list shows only the skills your character is untrained in.",
                                      lore_hint: "To become trained in a lore, search for its name.")
          expect(training[:candidates].map { |one| one['name'] }).to eq [ 'Arcana', 'Khazadi Lore', 'Stealth' ]
        end

        it "should list training alone when that's all the level owes" do
          found = AdvanceControls.skill_increases(advance_state({ 'raise skill' => [ 'Stealth', 'open untrained' ] }), [ 'training' ])

          expect(found.map { |one| one.slice(:slot, :line, :count) }).to eq [ { slot: 'untrained', line: 'training', count: 1 } ]
        end

        it "should offer only the skills a restricted increase names" do
          state = advance_state({ 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }, :skills => { 'Stealth' => 'trained' })

          expect(offered(state, 'skill choice')).to eq [ { 'name' => 'Acrobatics', 'from' => 'untrained', 'to' => 'trained', 'lore' => false },
                                                         { 'name' => 'Stealth', 'from' => 'trained', 'to' => 'expert', 'lore' => false } ]
        end

        it "should offer nothing once the increase is made" do
          state = advance_state({ 'raise skill' => [ 'Stealth' ] }, :advancement => { 'raise skill' => [ 'Stealth' ] })

          expect(offered(state)).to eq []
        end
      end

      describe "attribute boosts" do
        it "should give each attribute now and after a boost, marking a partial one" do
          found = AdvanceControls.boosts(advance_state({ 'raise ability' => Array.new(4, 'open') }))

          expect(found[:attributes]).to eq [
            { name: 'Strength', now: '+4', after: '+4, with a partial boost' }, { name: 'Dexterity', now: '+1', after: '+2' },
            { name: 'Constitution', now: '+2', after: '+3' }, { name: 'Intelligence', now: '+0', after: '+1' },
            { name: 'Wisdom', now: '+1', after: '+2' }, { name: 'Charisma', now: '+4, with a partial boost', after: '+5' }
          ]
          expect(found[:count]).to eq 4
          expect(found[:hint]).to eq "Choose four different attributes to boost."
          expect(found[:partial_hint]).to eq "A boost to an attribute that's already +4 or higher is a partial boost. You'll need two partial boosts to raise an attribute that's +4 or higher by 1."
        end
      end

      describe "an archetype's picks" do
        def archetype_config
          ConfigView.fixture(
            'pf2e' => { 'use_alignment' => true },
            'pf2e_archetype' => { 'Champion Archetype' => {}, 'Cleric Archetype' => { 'use_deity' => true } },
            'pf2e_archetype_specialty' => {
              'Champion Archetype' => { 'Justiciar' => { 'allowed_alignments' => [ 'OL' ] }, 'Beacon' => { 'allowed_alignments' => [ 'WL' ] } }
            },
            'pf2e_deities' => { 'Aleria' => { 'allowed_alignments' => [ 'WL' ], 'allowed_sanctifications' => [ 'Holy' ] } }
          )
        end

        def archetype_state(to_assign)
          CharState.build({ 'to_assign' => to_assign, 'faith' => { 'alignment' => 'OL' }, 'base_info' => { 'charclass' => 'Fighter' } },
                          :config => archetype_config)
        end

        it "should offer the values the pick would take, as a list to choose from" do
          state = archetype_state('archetype' => 'Champion Archetype', 'archetype_specialty' => 'open')

          expect(AdvanceControls.archetype(state, 'archetype_specialty', 'Choose your archetype specialty.'))
            .to eq(action: 'advance_archetype', type: 'specialty', line: 'Choose your archetype specialty.', heading: 'Your Archetype',
                   options: [ 'Justiciar' ], blocked: nil)
        end

        it "should say why a pick can't be made yet, with nothing to choose" do
          state = archetype_state('archetype' => 'Cleric Archetype', 'archetype_sanctification' => 'open')
          found = AdvanceControls.archetype(state, 'archetype_sanctification', 'line')

          expect(found[:options]).to eq []
          expect(found[:blocked]).to eq ChargenView.plain(I18n.t('pf2e.adv_archetype_sanctification_needs_deity'))
        end

        it "should name each kind by the type advance_archetype takes" do
          expect(AdvanceControls::ARCHETYPE_TYPES)
            .to eq('archetype_specialty' => 'specialty', 'archetype specialty choice' => 'specialtychoice',
                   'archetype key ability' => 'key ability', 'archetype deity' => 'deity', 'archetype_sanctification' => 'sanctification')
        end
      end

      describe "class feature options" do
        it "should offer only the options the pick takes" do
          state = advance_state({ 'class option' => { 'Second Path to Perfection' => %w(Fortitude Reflex Will) } },
                                :saves => { 'Path to Perfection' => [ 'Will' ] })

          expect(Advancement::Options.choices(state, 'Second Path to Perfection')).to eq %w(Fortitude Reflex)
        end
      end

      describe "languages" do
        it "should offer the languages the character doesn't know, by group" do
          found = AdvanceControls.languages(advance_state({ 'open languages' => [ 'open' ] }, :languages => [ 'Kamin' ]))

          expect(found[:groups]).to eq [ { label: 'Common', options: [ 'Silya' ] }, { label: 'Uncommon', options: [ 'Orcish' ] } ]
          expect(found[:hint]).to eq "You can learn a common or uncommon language."
          expect(found[:count]).to eq 1
        end
      end

      describe "the words around a spell pick" do
        it "should say how many spells a list takes, and what for" do
          expect(AdvanceMagicControls.list_line('repertoire', { '1' => %w(open Fear) }, :familiar => false))
            .to eq "Choose 2 1st-rank spells to add to your repertoire."
          expect(AdvanceMagicControls.list_line('spellbook', { 'cantrip' => [ 'open' ], '2' => %w(open open) }, :familiar => false))
            .to eq "Choose 1 cantrip and 2 2nd-rank spells to add to your spellbook."
          expect(AdvanceMagicControls.list_line('spellbook', { '1' => %w(open open) }, :familiar => true))
            .to eq "Choose 2 1st-rank spells for your familiar to learn."
          expect(AdvanceMagicControls.list_line('repertoire', { '1' => [ 'open' ] }, :archetype => 'Sorcerer Archetype'))
            .to eq "Choose 1 1st-rank spell to add to your Sorcerer Archetype repertoire."
        end

        it "should say a slot of any rank reaches up to a rank" do
          expect(AdvanceMagicControls.any_rank_line(1, 2)).to eq "Choose a spell of any rank up to 2nd."
          expect(AdvanceMagicControls.any_rank_line(3, 4)).to eq "Choose 3 spells of any rank up to 4th."
        end

        it "should say when the level reaches a new rank" do
          expect(AdvanceMagicControls.new_rank_line(3, 2)).to eq "Level 3 lets you cast 2nd-rank spells."
        end

        it "should word a signature spell and a spell to swap by rank" do
          expect(AdvanceMagicControls.signature_label('1')).to eq "1st-rank signature spell"
          expect(AdvanceMagicControls.swap_option('Fear', '1')).to eq "Fear (1st rank)"
          expect(AdvanceMagicControls.swap_option('Shield', 'cantrip')).to eq "Shield (cantrip)"
        end
      end

      describe "the dedications note" do
        def feats
          {
            'Alpha Dedication' => { 'feat_type' => %w(Charclass Dedication), 'assoc_archetype' => [ 'Alpha Archetype' ] },
            'Alpha Study' => { 'feat_type' => [ 'Charclass' ], 'assoc_archetype' => [ 'Alpha Archetype' ] },
            'Alpha Mastery' => { 'feat_type' => [ 'Charclass' ], 'assoc_archetype' => [ 'Alpha Archetype' ] }
          }
        end

        before(:each) do
          allow(Global).to receive(:read_config).and_call_original
          allow(Global).to receive(:read_config).with('pf2e_feats').and_return(feats)
        end

        def note(*held)
          AdvanceOptions.dedications_note(matrix_char(:feats => { 'charclass' => held }))
        end

        it "should say nothing with no archetype, or with two of its feats" do
          expect(note).to be_nil
          expect(note('Alpha Dedication', 'Alpha Study', 'Alpha Mastery')).to be_nil
        end

        it "should name the archetype with none of its feats" do
          expect(note('Alpha Dedication')).to eq "You can't select another Dedication feat until you have two Alpha Archetype feats besides Alpha Dedication. You don't have any other Alpha Archetype feats yet."
        end

        it "should name the one feat the character has" do
          expect(note('Alpha Dedication', 'Alpha Study')).to eq "You can't select another Dedication feat until you have two Alpha Archetype feats besides Alpha Dedication. You have one Alpha Archetype feat: Alpha Study."
        end
      end

      describe "what a refusal says" do
        def said(code, key, args = {})
          AdvanceWeb.refused(Err.new(code, key, args), 5)
        end

        it "should word each refusal that names a command for the tab" do
          undo = "Your advancement choices changed in a way that Undo can't change. To edit an earlier choice, reset level advancement."

          expect(said(:not_advancing, 'pf2e.not_advancing')).to eq "Your character isn't in level advancement right now."
          expect(said(:draft_closed, 'pf2e.draft_closed')).to eq "Your character isn't in level advancement right now."
          expect(said(:cannot_advance, 'pf2e.already_advancing')).to eq "You've already started level advancement."
          expect(said(:changed_elsewhere, 'pf2e.draft_changed_elsewhere')).to eq undo
          expect(said(:outstanding, 'pf2e.cg_step_text', 'text' => 'You have a skill to raise.'))
            .to eq "You still have choices to make before you can finish advancing to level 5."
          expect(said(:cannot_advance, 'pf2e.already_in_encounter')).to start_with "You can't advance to level 5 while"
        end

        it "should give any other refusal in the game's own words" do
          expect(said(:boost_count, 'pf2e.adv_ability_boost_count')).to eq "You must select four different attribute boosts."
        end
      end

      it "should have every key the tab's writes use in the locale, with no game command in it" do
        (AdvanceControls::WORDS + AdvanceOptions::WORDS + AdvanceWeb::WORDS + AdvanceView::WRITE_WORDS + AdvanceFeatGains::WORDS +
         AdvanceMagicControls::WORDS).each do |key|
          name = key.delete_prefix('pf2e.')

          expect(locale).to have_key(name), name
          (locale[name].is_a?(Hash) ? locale[name].values : [ locale[name] ]).each { |line| expect(line).to_not match(/%x|advance\/|'advance/), name }
        end
      end
    end
  end
end
