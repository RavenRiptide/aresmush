require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The pure parts of the portal's Level Advancement tab: when the tab shows, and the words it uses for each
    # state.
    describe "AdvanceView" do
      ADVANCE_VIEW_KEYS = %w(advance_web_xp advance_web_cost advance_web_blocked_encounter
                             advance_web_blocked_familiar advance_web_blocked_xp advance_web_blocked_max advance_web_advancing advance_web_chosen_none
                             advance_web_left_signature).freeze

      def locale
        @locale ||= YAML.load_file(File.join(__dir__, '..', 'locales', 'locale_en.yml'))['en']['pf2e']
      end

      before(:each) do
        allow(Global).to receive(:read_config).and_call_original
        allow(Global).to receive(:read_config).with('pf2e', 'max_level').and_return(20)
      end

      describe :tab? do
        def tab(level: 1, xp: 0, advancing: false)
          AdvanceView.tab?(:level => level, :xp => xp, :advancing => advancing, :max_level => 20)
        end

        it "should hide the tab below the cost of a level" do
          expect(tab(xp: ADVANCEMENT_XP_COST - 1)).to be false
        end

        it "should show the tab at the cost of a level" do
          expect(tab(xp: ADVANCEMENT_XP_COST)).to be true
        end

        it "should show the tab during a level-up, whatever the XP" do
          expect(tab(xp: 0, advancing: true)).to be true
        end

        it "should hide the tab at the maximum level" do
          expect(tab(level: 20, xp: 5000)).to be false
        end
      end

      describe :intro do
        it "should say a ready character can gain the level and what it costs" do
          said = AdvanceView.intro('ready', :name => 'Brannoc', :level => 5, :charclass => 'Fighter', :xp => 1250)

          expect(said).to eq [
            "You have 1,250 XP, so your character can start advancing to level 5. Gaining a level costs 1,000 XP, which is deducted from your XP total when you finish the level."
          ]
        end

        it "should say nothing before a blocked character's reason" do
          said = AdvanceView.intro('blocked', :name => 'Ysolde', :level => 3, :charclass => 'Alchemist', :xp => 12000)

          expect(said).to eq []
        end

        it "should say only that a level is in progress, whether or not a choice is left" do
          said = AdvanceView.intro('advancing', :name => 'Brannoc', :level => 5, :charclass => 'Fighter', :xp => 1250)

          expect(said).to eq [ "Brannoc is gaining level 5 as a fighter. Your sheet changes when you finish the level." ]
        end

        it "should name no game command" do
          %w(start_in_game choose_in_game all_chosen).each { |name| expect(locale).not_to have_key("advance_web_#{name}") }
        end
      end

      describe :reason do
        it "should say an encounter blocks the level, and when it can start" do
          err = Err.new(:cannot_advance, 'pf2e.already_in_encounter')

          expect(AdvanceView.reason(err, :level => 5))
            .to eq "You can't advance to level 5 while your character is in an active encounter. You can start level advancement once the encounter ends."
        end

        it "should say a familiar awaiting approval blocks the level" do
          err = Err.new(:cannot_advance, 'pf2e.familiar_blocks_advance')

          expect(AdvanceView.reason(err, :level => 5))
            .to eq "Your familiar is awaiting staff approval, so you can't advance to level 5 yet. You can start level advancement once staff approve your familiar."
        end

        it "should say how much XP the level takes and how much the character has" do
          err = Err.new(:cannot_advance, 'pf2e.not_enough_xp')

          expect(AdvanceView.reason(err, :level => 5, :xp => 250))
            .to eq "Your character needs 1,000 XP to start advancing to level 5. You have 250 XP."
        end

        it "should say a character is at the highest level" do
          err = Err.new(:cannot_advance, 'pf2e.already_max_level')

          expect(AdvanceView.reason(err, :level => 20)).to eq "Your character is level 20, the highest level in this game."
        end

        it "should give any other reason in the game's own words, without colour codes" do
          err = Err.new(:boost_count, 'pf2e.adv_ability_boost_count')

          expect(AdvanceView.reason(err, :level => 5)).to eq "You must select four different attribute boosts."
        end
      end

      describe :left_lines do
        # Each line the game can give for a level, and the tab's wording for it.
        LEFT_WORDING = [
          [ [ 'pf2e.adv_item_feat', { 'value' => 'class' } ], "Choose your class feat." ],
          [ [ 'pf2e.adv_item_feat', { 'value' => 'skill' } ], "Choose your skill feat." ],
          [ [ 'pf2e.adv_item_raise', { 'item' => 'skill' } ], "Choose your skill increase." ],
          [ [ 'pf2e.adv_item_skill_choice', {} ], "Choose your skill increase." ],
          [ [ 'pf2e.adv_item_raise_untrained_skill', {} ], "Choose an untrained skill to become trained in." ],
          [ [ 'pf2e.adv_item_raise_untrained_skill_multiple', { 'count' => 2 } ], "Choose 2 untrained skills to become trained in." ],
          [ [ 'pf2e.adv_item_raise_ability', {} ], "Choose your attribute boosts." ],
          [ [ 'pf2e.adv_item_language', { 'count' => 1 } ], "Choose your remaining languages." ],
          [ [ 'pf2e.adv_item_class_option_select', { 'name' => 'Fighter Weapon Mastery', 'name_downcase' => 'fighter weapon mastery' } ],
            "Make your choice for Fighter Weapon Mastery." ],
          [ [ 'pf2e.adv_item_feat_choice_pending', { 'choice' => 'Assurance', 'summary' => 'a skill for Assurance' } ],
            "Make your choice for Assurance." ],
          [ [ 'pf2e.adv_item_retrain', { 'feat' => 'Familiar', 'type' => 'class', 'level' => 1 } ],
            "Choose a feat to replace Familiar, your 1st-level class feat." ],
          [ [ 'pf2e.adv_item_spells', { 'options' => 'repertoire' } ], "Choose the spells in your repertoire." ],
          [ [ 'pf2e.adv_item_archetype_spellbook', { 'archetype' => 'Wizard' } ], "Choose the spells in your Wizard spellbook." ],
          [ [ 'pf2e.adv_item_archetype_repertoire', { 'archetype' => 'Sorcerer' } ], "Choose the spells in your Sorcerer repertoire." ],
          [ [ 'pf2e.adv_item_innate_spells', {} ], "Choose your innate spells." ],
          [ [ 'pf2e.adv_item_signaturespells', {} ], "Choose your signature spells." ],
          [ [ 'pf2e.adv_item_archetype_specialty', {} ], "Choose your archetype specialty." ],
          [ [ 'pf2e.adv_item_archetype_specialty_choice', {} ], "Make your choice for your archetype specialty." ],
          [ [ 'pf2e.adv_item_archetype_key_ability', {} ], "Choose your archetype's key attribute." ],
          [ [ 'pf2e.adv_item_archetype_deity', {} ], "Choose a deity for your archetype." ],
          [ [ 'pf2e.adv_item_archetype_sanctification', {} ], "Choose a sanctification for your archetype." ],
          [ [ 'pf2e.adv_item_grants', { 'feat' => 'Cleric Dedication' } ], "Make the choice the Cleric Dedication feat gives you." ]
        ].freeze

        # The familiar's lines name its box in bold, so they come as HTML.
        FAMILIAR_WORDING = [
          [ [ 'pf2e.familiar_review_setup', {} ], "Finish setting up your familiar in the Familiar or Pet section." ],
          [ [ 'pf2e.familiar_review_setup_pet', {} ], "Finish setting up your pet in the Familiar or Pet section." ]
        ].freeze

        FAMILIAR_WORDING.each do |(item, line)|
          it "should word #{item[0]} with its box's name in bold" do
            found = AdvanceView.left_lines([ item ]).first

            expect(AnsiFormatter.strip_ansi(found.gsub(/<[^>]+>/, '')).strip).to eq line
            expect(found).to include '<strong>Familiar or Pet</strong>'
          end
        end

        it "should leave every other line plain" do
          LEFT_WORDING.each do |(item, line)|
            found = AdvanceView.left_lines([ item ]).first
            expect(found).to eq line
          end
        end

        LEFT_WORDING.each do |(item, line)|
          it "should word #{item[0]} as the portal does" do
            expect(AdvanceView.left_lines([ item ])).to eq [ line ]
          end
        end

        it "should call a dedication slot an archetype feat" do
          expect(AdvanceView.left_lines([ [ 'pf2e.adv_item_feat', { 'value' => 'dedication' } ] ]))
            .to eq [ "Choose your archetype feat." ]
        end

        it "should give a line it has no wording for in the game's own words" do
          expect(AdvanceView.left_lines([ [ 'pf2e.adv_item_raise', { 'item' => 'lore' } ] ])).to eq [ "You have a lore to raise." ]
        end

        it "should have its own wording for every line the game can say is left" do
          source = File.read(File.join(__dir__, '..', 'advancement', 'outstanding.rb'))
          said = source.scan(/'(pf2e\.(?:adv_item|familiar_review)_[a-z_]+)'/).flatten.uniq

          expect(said).not_to be_empty
          said.each { |key| expect(AdvanceView::WEB_WORDING).to have_key(key), key }
        end
      end

      it "should have every key it uses in the locale" do
        ADVANCE_VIEW_KEYS.each { |key| expect(locale).to have_key(key), key }
        AdvanceView::REASONS.each_value { |key| expect(locale).to have_key(key.delete_prefix('pf2e.')), key }
        AdvanceView::WEB_TODO_KEYS.each { |key| expect(locale).to have_key(key.delete_prefix('pf2e.')), key }
        AdvanceView::PICKER_WORDS.each_value { |key| expect(locale).to have_key(key.delete_prefix('pf2e.')), key }
        AdvanceView::SPELL_WORDS.each_value { |key| expect(locale).to have_key(key.delete_prefix('pf2e.')), key }
        expect(locale).to have_key('advance_web_spell_swap')
      end
    end
  end
end
