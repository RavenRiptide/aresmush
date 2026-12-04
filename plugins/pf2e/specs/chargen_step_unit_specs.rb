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
            key, _words = row['label'].call({ 'element' => 'ancestry', 'stage' => 'info', 'checkpoint' => 'info' }, nil)
            expect(locale).to have_key(key.sub('pf2e.', '')), name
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

        it "should record a familiar's or companion's pick as a step only before approval" do
          %w(set_familiar_detail choose_specific_familiar choose_pet_abilities make_familiar_choice name_companion).each do |name|
            row = ChargenStep::ACTIONS[name]

            expect(ChargenStep.journaled?(row, char)).to be(true), name
            expect(ChargenStep.journaled?(row, char(:is_approved? => true))).to be(false), name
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
