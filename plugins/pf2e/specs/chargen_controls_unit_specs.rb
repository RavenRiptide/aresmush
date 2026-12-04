require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The option lists the chargen tab offers, the words it uses for what's left, and what it says after a
    # commit, with no database.
    describe ChargenControls do

      def locale
        @locale ||= YAML.load_file('plugins/pf2e/locales/locale_en.yml')['en']['pf2e']
      end

      describe "basic information headings" do
        it "should put every field under exactly one heading, in the order the fields are asked" do
          expect(ChargenControls::INFO_SECTIONS.flat_map(&:last)).to eq ChargenControls::INFO_FIELDS
        end
      end

      describe "boost options" do
        def state(working)
          CharState.build({ 'boosts_working' => working, 'baseinfo_locked' => true })
        end

        it "should offer an open slot every attribute the source doesn't already boost" do
          options = Chargen::Boosts.slot_options(state('free' => [ 'Strength', 'open' ]), 'free')

          expect(options.first).to be_nil
          expect(options.last).to eq %w(Dexterity Constitution Intelligence Wisdom Charisma)
        end

        it "should offer a slot with a list only that list" do
          options = Chargen::Boosts.slot_options(state('background' => [ [ 'Intelligence', 'Wisdom' ], 'Wisdom' ]), 'background')

          expect(options).to eq [ [ 'Intelligence' ], nil ]
        end

        it "should read a source given as one attribute" do
          expect(Chargen::Boosts.slot_options(state('charclass' => 'Wisdom'), 'charclass')).to eq [ nil ]
        end

        it "should offer only what set would take" do
          working = { 'free' => [ 'Strength', 'open' ] }
          offered = Chargen::Boosts.slot_options(state(working), 'free').last

          offered.each { |ability| expect(Chargen::Boosts.set(state(working), 'type' => 'free', 'ability' => ability).ok?).to be(true), ability }
          expect(Chargen::Boosts.set(state(working), 'type' => 'free', 'ability' => 'Strength').ok?).to be false
        end
      end

      describe "free skill candidates" do
        def state(skills)
          config = ConfigView.fixture('pf2e_skills' => { 'Arcana' => {}, 'Stealth' => {}, 'Secret Lore' => { 'hidden' => true },
                                                         'Herbalism Lore' => { 'lore_groups' => [ 'nature' ] } })
          CharState.build({}, :sheet => { 'skills' => skills }, :config => config)
        end

        it "should leave out hidden skills and those already trained" do
          expect(Chargen::Skills.candidates(state('Arcana' => 'trained'))).to eq [ 'Herbalism Lore', 'Stealth' ]
        end

        it "should keep a skill listed as untrained" do
          expect(Chargen::Skills.candidates(state('Arcana' => 'untrained'))).to include 'Arcana'
        end
      end

      describe "the languages a player may choose" do
        def state(groups)
          CharState.build({}, :config => ConfigView.fixture('pf2e' => { 'can_select_language' => groups }))
        end

        it "should name the groups chargen allows, from the config" do
          expect(ChargenControls.language_groups(state([ 'common', 'uncommon' ]))).to eq 'common or uncommon'
          expect(ChargenControls.language_groups(state([ 'common' ]))).to eq 'common'
        end
      end

      describe "the tab's words" do
        it "should word every open choice of steps 2 and 3 without its command" do
          keys = %w(cg_todo_boosts cg_todo_key_attribute cg_todo_score_too_high cg_todo_free_skills cg_todo_bg_skill
                    cg_todo_class_skills cg_todo_specialty_skill cg_todo_languages)

          keys.each do |key|
            web = key.sub('cg_todo_', 'cg_web_left_')

            expect(locale).to have_key(web), web
            expect(locale[web]).to_not include('%{command}'), web
          end
        end

        it "should have each step's warnings" do
          ChargenControls::BACK.each_value { |row| expect(locale).to have_key(row['warning'].sub('pf2e.', '')) }
          ChargenWeb::LOCKED.each_value { |key| expect(locale).to have_key(key.sub('pf2e.', '')) }
        end

        it "should count in both plural forms" do
          %w(cg_web_free_skills cg_web_languages_left cg_web_spell_count_cantrips cg_web_spell_count_rank
             cg_web_spells_left_cantrips cg_web_spells_left_rank).each do |key|
            expect(locale[key].keys).to contain_exactly('one', 'other'), key
          end
        end

        it "should word every open choice of step 4's magic and creatures without its command" do
          keys = %w(cg_todo_divine_font cg_todo_makeshift cg_todo_innate cg_todo_repertoire cg_todo_spellbook
                    cg_todo_familiar cg_todo_pet cg_todo_companion)

          (keys.map { |key| key.sub('cg_todo_', 'cg_web_left_') } + [ 'cg_web_left_familiar_spells' ]).each do |web|
            expect(locale).to have_key(web), web
            expect(locale[web]).to_not include('%{command}'), web
          end
        end
      end

      describe "step 4's spell words" do
        it "should count a list's picks by rank, cantrips first" do
          expect(ChargenControls.spell_counts('1' => %w(open open open open open), 'cantrip' => [ 'Daze' ] + [ 'open' ] * 9))
            .to eq '10 cantrips and 5 1st-rank spells'
          expect(ChargenControls.spell_counts('cantrip' => [ 'open' ])).to eq '1 cantrip'
        end

        it "should say how many picks a rank has left" do
          expect(ChargenControls.spells_left('cantrip', 1)).to eq 'Choose 1 more cantrip.'
          expect(ChargenControls.spells_left('2', 3)).to eq 'Choose 3 more 2nd-rank spells.'
        end

        it "should head a rank's picker and label its rows" do
          expect(ChargenControls.spell_heading('cantrip')).to eq 'Choose a Cantrip'
          expect(ChargenControls.spell_heading('1')).to eq 'Choose a 1st-Rank Spell'
          expect(ChargenControls.spell_rank_label('cantrip')).to eq 'Cantrip'
          expect(ChargenControls.spell_rank_label('3')).to eq '3rd'
        end

        it "should word an innate spell still to choose by its grant" do
          expect(ChargenControls.innate_line('level' => 'cantrip', 'tradition' => 'arcane')).to eq 'Choose one arcane cantrip as an innate spell.'
          expect(ChargenControls.innate_line('level' => 2, 'tradition' => 'occult')).to eq 'Choose one occult 2nd-rank spell as an innate spell.'
          expect(ChargenControls.innate_line('level' => 0, 'tradition' => '')).to eq 'Choose one cantrip as an innate spell.'
          expect(ChargenControls.innate_line('level' => 1)).to eq 'Choose one 1st-rank spell as an innate spell.'
        end
      end

      describe "what a step 4 pick tells the tab" do
        it "should say what was done in the step's own words" do
          expect(ChargenWeb.notices('name_companion', { 'name' => 'Ash' }, [], { 'name' => 'Ash' }))
            .to eq [ 'You named your animal companion Ash.' ]
          expect(ChargenWeb.notices('learn_innate_spell', { 'rank' => '0', 'spell' => 'Daze' }, [], { 'spell' => 'Daze', 'old' => nil }))
            .to eq [ 'You chose Daze as an innate spell.' ]
        end
      end

      describe "what a commit tells the tab" do
        it "should say the stage is locked in and name the choices it opened" do
          entries = [ { 'text' => 'Setting up...', 'kind' => 'progress' },
                      { 'text' => 'choices', 'kind' => 'choices', 'options' => [ 'Voice of Nature' ] } ]

          said = ChargenWeb.notices('commit_stage', { 'stage' => 'info' }, entries)

          expect(said.size).to eq 2
          expect(said.last).to include 'Voice of Nature'
        end

        it "should say nothing after other choices" do
          expect(ChargenWeb.notices('set_boost', {}, [])).to eq []
        end
      end

      describe "the tab's arguments" do
        it "should keep text and drop anything else" do
          cleaned = ChargenWeb.clean('element' => ' ancestry ', 'nested' => { 'x' => 1 }, 'list' => [ 1 ], :value => 'Khazad')

          expect(cleaned).to eq('element' => 'ancestry', 'value' => 'Khazad')
        end

        it "should take no arguments as none" do
          expect(ChargenWeb.clean(nil)).to eq({})
        end
      end
    end
  end
end
