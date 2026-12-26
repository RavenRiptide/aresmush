require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # What a heritage gives beyond the picks it opens, held against the shipped config.
    describe "what a heritage gives" do
      let(:heritages) { YAML.load_file("game/config/pf2e_heritages.yml")['pf2e_heritage'] }

      def source(name)
        { 'name' => name, 'rules' => heritages[name]['rules'], 'item' => { 'level' => 5 } }
      end

      # The degree changes a save or check would get, with these circumstances.
      def adjustments(name, domains, options)
        Rules.adjustments([ source(name) ], domains, options)
      end

      # The bonuses a figure would get, with these circumstances.
      def bonuses(name, domains, options)
        heritages[name]['rules'].select do |row|
          row['key'] == 'FlatModifier' && Domains.matches?(Array(row['selector']), domains) && Predicate.test(row['predicate'], options)
        end.map { |row| row['value'] }
      end

      let(:better) { [ { 'success' => 'one-degree-better' } ] }
      let(:fortitude) { Domains.for('save', 'Fortitude', 'Constitution') }
      let(:will) { Domains.for('save', 'Will', 'Wisdom') }
      let(:athletics) { Domains.for('skill', 'Athletics', 'Strength') }

      it "should improve a success on the saves each one is about" do
        expect(adjustments('Gutsy', will, Resolve.save_facts(%w{emotion}))).to eq better
        expect(adjustments('Death Warden', fortitude, Resolve.save_facts(%w{void}))).to eq better
        expect(adjustments('Death Warden', fortitude, [ 'origin:mode:undead' ])).to eq better
        expect(adjustments('Jinxed-egalrin', will, Resolve.save_facts(%w{curse}))).to eq better
        expect(adjustments('Sewer Kailli', fortitude, Resolve.save_facts(%w{poison}))).to eq better
        expect(adjustments('Irongut', fortitude, Resolve.save_facts(%w{poison ingested}))).to eq better
        expect(adjustments('Irongut', will, Resolve.save_facts(%w{poison ingested}))).to eq []
      end

      it "should leave any other save alone" do
        %w{Gutsy Jinxed-egalrin Irongut}.push('Death Warden', 'Sewer Kailli').each do |name|
          expect(adjustments(name, fortitude, Resolve.save_facts(%w{fire}))).to eq []
        end
      end

      it "should improve a Sewer kailli's critical failure only beside a class feature that improves a success" do
        poison = Resolve.save_facts(%w{poison})

        expect(adjustments('Sewer Kailli', fortitude, poison + [ 'feature:juggernaut' ])).to include('criticalFailure' => 'one-degree-better')
        expect(adjustments('Sewer Kailli', fortitude, poison)).not_to include('criticalFailure' => 'one-degree-better')
      end

      it "should give each bonus where its circumstance holds" do
        expect(bonuses('Grave', fortitude, Resolve.save_facts(%w{death}))).to eq [ 1 ]
        expect(bonuses('Sewer Kailli', fortitude, Resolve.save_facts(%w{disease}))).to eq [ 1 ]
        expect(bonuses('Irongut', fortitude, [ 'ingested' ])).to eq [ 2 ]
        expect(bonuses('Rainfall', athletics, [ 'action:climb' ])).to eq [ 2 ]
        expect(bonuses('Rainfall', athletics, [ 'action:trip' ])).to eq []
        expect(bonuses('Rainfall', fortitude, Resolve.save_facts(%w{disease}))).to eq [ 1 ]
        expect(bonuses('Seer', Domains.for('skill', 'Arcana', 'Intelligence'), [ 'action:identify-magic' ])).to eq [ 1 ]
        expect(bonuses('Seer', Domains.for('skill', 'Arcana', 'Intelligence'), [ 'action:decipher-writing' ])).to eq []
        expect(bonuses('Seer', Domains.for('skill', 'Arcana', 'Intelligence'), [ 'action:decipher-writing', 'magical' ])).to eq [ 1 ]
      end

      it "should make a Rock khazad harder to move, by their DC and by their save" do
        dc = fortitude + Resolve.dc_domains('save', 'fortitude')

        expect(bonuses('Rock', dc, [ 'action:shove' ])).to eq [ 2 ]
        expect(bonuses('Rock', dc, [ 'action:grapple' ])).to eq []
        expect(bonuses('Rock', fortitude, [ 'action:shove' ])).to eq []
        expect(bonuses('Rock', fortitude, [ 'inflicts:prone' ])).to eq [ 2 ]
      end

      it "should tell a defender's rules what is tried against a save's DC, and no other" do
        expect(Resolve.attempted('reflex', [ 'action:trip' ])).to eq [ 'action:trip' ]
        expect(Resolve.attempted('stealth', [ 'action:seek' ])).to eq []
        expect(Resolve.attempted('ac', [ 'action:trip' ])).to eq []
      end

      it "should say which conditions a spell's save is against" do
        mechanics = { 'outcomes' => { 'failure' => [ { 'condition' => 'Prone' }, { 'persists' => '1d6' } ], 'success' => [] } }

        expect(Acting.inflicted(mechanics)).to eq [ 'inflicts:prone' ]
      end

      it "should improve a Pantli ciith's Climb" do
        expect(adjustments('Pantli', athletics, [ 'action:climb' ])).to eq better
        expect(adjustments('Pantli', athletics, [ 'action:swim' ])).to eq []
      end

      it "should make a Dogtooth egalrin's beak deadly and no other attack" do
        found = ->(slug) { Rules.strike_adjustments([ source('Dogtooth') ], [], [ "item:slug:#{slug}" ]).map { |one| one['value'] } }

        expect(found.call('beak')).to eq [ 'deadly-d8' ]
        expect(found.call('fist')).to eq []
      end

      it "should add a Hillock bassin's level to a night's rest and to Treat Wounds" do
        healing = Domains.for('healing')

        expect(bonuses('Hillock', healing, [ 'overnight' ])).to eq [ '@actor.level' ]
        expect(bonuses('Hillock', healing, [ 'action:treat-wounds' ])).to eq [ '@actor.level' ]
        expect(bonuses('Hillock', healing, [])).to eq []
      end

      it "should use no setting the game doesn't read" do
        read = %w{special feat skills languages bonus_languages action reaction attack magic_stats movement traits ancestry_HP
                  choose_feat change_vision rare rules daily_choice casts_as condition_rules affliction_recovery defense feat_choice
                  reminder}

        # `circumstance` on Arctic is left from an older layout and says nothing.
        unread = heritages.transform_values { |info| info.keys - read - [ 'circumstance' ] }.reject { |_name, keys| keys.empty? }

        expect(unread).to eq({})
      end

      it "should name heritages this game has in the feats that ask about one" do
        feats = YAML.load_file("game/config/pf2e_feat_ancestry.yml")['pf2e_feats']
        slugs = heritages.keys.map { |name| "heritage:#{Domains.slug(name)}" }

        [ 'City Scavenger', "Gecko's Grip", 'Swift Swimmer', 'Irrepressible (Bassin)' ].each do |feat|
          expect(feats[feat]['rules'].to_s.scan(/heritage:[a-z-]+/) - slugs).to eq []
        end
      end

      describe "a Strong-Blooded khazad's recovery" do
        def moved(degree, virulent, traits = %w{poison})
          allow(FeatKeys).to receive(:rows).and_return([ [ 'Strong-Blooded', heritages['Strong-Blooded']['affliction_recovery'].first ] ])

          Afflictions.recovered(nil, { 'traits' => traits, 'virulent' => virulent, 'successes' => 0 }, degree)
        end

        it "should ease a poison by 2 stages for a success and 3 for a critical success" do
          expect([ moved(Degree::SUCCESS, false), moved(Degree::CRITICAL_SUCCESS, false) ]).to eq [ -2, -3 ]
        end

        it "should ease a virulent one by 1 and 2, on every success" do
          expect([ moved(Degree::SUCCESS, true), moved(Degree::CRITICAL_SUCCESS, true) ]).to eq [ -1, -2 ]
        end

        it "should change neither a failure nor a disease" do
          expect(moved(Degree::FAILURE, false)).to eq 1
          expect(moved(Degree::SUCCESS, false, %w{disease})).to eq(-1)
        end
      end

      describe "Fast Recovery" do
        let(:rows) { YAML.load_file("game/config/pf2e_feat_general.yml")['pf2e_feats']['Fast Recovery']['affliction_recovery'] }

        def moved(traits, save, virulent = false)
          allow(FeatKeys).to receive(:rows).and_return(rows.map { |row| [ 'Fast Recovery', row ] })

          [ Degree::SUCCESS, Degree::CRITICAL_SUCCESS ].map do |degree|
            Afflictions.recovered(nil, { 'traits' => traits, 'save' => save, 'virulent' => virulent, 'successes' => 0 }, degree)
          end
        end

        it "should ease a disease or a poison further on a Fortitude save, and a virulent one by 1 less" do
          expect(moved(%w{disease}, 'fortitude')).to eq [ -2, -3 ]
          expect(moved(%w{poison}, 'fortitude')).to eq [ -2, -3 ]
          expect(moved(%w{poison}, 'fortitude', true)).to eq [ -1, -2 ]
        end

        it "should change neither another save nor another affliction" do
          expect(moved(%w{poison}, 'will')).to eq [ -1, -2 ]
          expect(moved(%w{curse}, 'fortitude')).to eq [ -1, -2 ]
        end
      end

      describe "a Jinxed egalrin gaining doomed" do
        let(:holder) { double(:name => 'Kes', :pf2_conditions => {}) }

        def gaining(value, passes)
          allow(ConditionFeats).to receive(:rules).and_return([ [ 'Jinxed-egalrin', heritages['Jinxed-egalrin']['condition_rules'].first ] ])
          allow(Resolve).to receive(:flat).with(17).and_return({ 'die' => passes ? 18 : 3, 'dc' => 17, 'success' => passes })

          ConditionFeats.gaining(holder, 'Doomed', nil, value)
        end

        it "should gain 1 less on a successful flat check, and none at all of doomed 1" do
          expect(gaining(2, true)).to eq 1
          expect(gaining(1, true).code).to eq :condition_resisted
        end

        it "should gain all of it on a failed one" do
          expect(gaining(2, false)).to eq 2
        end
      end

      describe "a Fey-Touched gnome's cantrip" do
        let(:grants) do
          [ { 'name' => 'Ignition', 'level' => 'cantrip', 'tradition' => 'primal', 'cast_stat' => 'Charisma', 'daily' => 'feytouched' },
            { 'name' => 'Daze', 'level' => 'cantrip', 'tradition' => 'primal', 'cast_stat' => 'Charisma' } ]
        end
        let(:char) { double(:pf2_daily_choices => { 'feytouched' => { 'pick' => 'Frostbite' } }) }
        let(:magic) { double(:character => char, :innate_spells => grants) }

        before(:each) do
          allow(DailyChoices).to receive(:in_force).and_return('feytouched' => [ { 'pick' => 'Frostbite' }, { 'pick' => 'innate_cantrip' } ])
        end

        it "should be the one picked today, and leave what is stored alone" do
          expect(Pf2emagic::Entries.innate_in_play(magic).map { |one| one['name'] }).to eq [ 'Frostbite', 'Daze' ]
          expect(Pf2emagic::Entries.innate_grants(magic).map { |one| one['name'] }).to eq [ 'Ignition', 'Daze' ]
        end

        it "should be the one in their spellcasting entry" do
          entry = { 'category' => 'innate', 'tradition' => 'primal', 'ability' => 'Charisma', 'known' => { 'cantrip' => [ 'Ignition', 'Daze' ] } }

          expect(DailySpells.innate_entries(magic, [ entry ]).first['known']).to eq('cantrip' => [ 'Frostbite', 'Daze' ])
        end

        it "should keep its daily choice through the ledger" do
          expect(Ledger.innate_record(grants.first)['daily']).to eq 'feytouched'
          expect(Ledger.innate_record(grants.last)).not_to have_key('daily')
        end
      end

      describe "a Mountainkeeper egalrin's spells" do
        let(:char) { double(:pf2_base_info => { 'heritage' => 'Mountainkeeper' }) }

        before(:each) do
          feats = YAML.load_file("game/config/pf2e_feat_ancestry.yml")['pf2e_feats']

          allow(Global).to receive(:read_config).with('pf2e_heritage', 'Mountainkeeper').and_return(heritages['Mountainkeeper'])
          allow(Global).to receive(:read_config).with('pf2e_feats', "Storm's Lash").and_return(feats["Storm's Lash"])
          allow(Pf2e).to receive(:feats_in_play).and_return([ "Storm's Lash" ])
        end

        it "should be cast as the tradition they say" do
          expect(Pf2emagic.innate_cast_as(char, 'Vitality Lash', [ 'Divine' ])).to eq 'divine'
          expect(Pf2emagic.innate_cast_as(char, 'Electric Arc', [ 'divine' ])).to eq 'divine'
        end

        it "should stay as they are when neither is said, or the spell came from elsewhere" do
          expect(Pf2emagic.innate_cast_as(char, 'Vitality Lash', [ 'arcane' ])).to be_nil
          expect(Pf2emagic.innate_cast_as(char, 'Daze', [ 'divine' ])).to be_nil
        end
      end
    end

    describe HeritageReminder do
      let(:feats) { YAML.load_file("game/config/pf2e_feat_ancestry.yml")['pf2e_feats'] }
      let(:heritages) { YAML.load_file("game/config/pf2e_heritages.yml")['pf2e_heritage'] }

      def reminders(heritage, held = [], chosen = [])
        allow(Global).to receive(:read_config).with('pf2e_feats').and_return(feats)
        allow(Global).to receive(:read_config).with('pf2e_heritage', anything) { |_section, name| heritages[name] }
        allow(Pf2e).to receive(:feats_in_play).and_return(held)
        allow(Pf2e).to receive(:choice_labels_for).and_return(chosen)

        HeritageReminder.of(double(:pf2_base_info => { 'heritage' => heritage }))
      end

      it "should remind a player of what depends on the scene" do
        expect(reminders('Skyborn')).to eq [ 'You take no damage from falling, regardless of the distance.' ]
      end

      it "should say nothing for a heritage the game plays out in full, or for no heritage" do
        expect(reminders('Cavern')).to eq []
        expect(reminders('')).to eq []
      end

      it "should show the heritage chosen for Sil Atavism" do
        expect(reminders('Silyara', [ 'Sil Atavism' ], [ 'Whisper' ])).to eq [ heritages['Whisper']['reminder'] ]
        expect(reminders('Silyara', [ 'Sil Atavism' ], [ 'Cavern' ])).to eq []
      end
    end

    describe "a Skilled human's skill at 5th level" do
      let(:heritages) { YAML.load_file("game/config/pf2e_heritages.yml")['pf2e_heritage'] }
      let(:block) { heritages['Skilled']['feat_choice']['Skilled Heritage'] }

      def clause(rank)
        allow(DraftSheet).to receive(:of) { double(:skill_prof => rank) }

        Pf2e.level_clause(double, Pf2e.choice_at_level(block, 'Arcana', 5), 'Arcana')
      end

      it "should go from trained to expert" do
        expect(clause('trained')).to eq({ 'raise_skill' => [ 'Arcana' ] })
      end

      it "should stay where it is once they are an expert or better" do
        expect(clause('expert')).to eq({})
        expect(clause('master')).to eq({})
      end

      it "should not change at any other level" do
        expect((1..20).select { |level| Pf2e.choice_at_level(block, 'Arcana', level) }).to eq [ 5 ]
      end
    end

    describe "a heritage in chargen", :dbtest => true do
      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config
      end

      after(:each) { @char&.delete }

      def built(ancestry, heritage)
        @char = Character.create(:name => "Heritage#{rand(1000000)}")
        AutoBuilder.new(@char).build_level_one('Fighter', :ancestry => ancestry, :heritage => heritage)

        @char = Character[@char.id]
      end

      it "should train a Winter oruch in Survival" do
        char = built('Oruch', 'Winter')

        expect(Pf2eSkills.get_skill_prof(char, 'Survival')).to eq 'trained'
        expect(char.pf2_traits).not_to include('Winter Oruch')
      end

      [ [ 'Oruch', 'Deep Oruch', 'Terrain Expertise', 'Underground' ],
        [ 'Ciith', 'Otocami', 'Terrain Stalker', 'Underbrush' ] ].each do |ancestry, heritage, feat, terrain|
        it "should give #{heritage} #{feat} with #{terrain} chosen" do
          char = built(ancestry, heritage)

          expect(DraftSheet.of(char).feat_names).to include(feat.upcase)
          expect(Pf2e.choice_labels_for(char, feat)).to include(terrain)
        end
      end

      it "should keep which skill a Skilled human chose, and make them an expert in it at 5th level" do
        @char = Character.create(:name => "Heritage#{rand(1000000)}")
        builder = AutoBuilder.new(@char)
        builder.build_level_one('Fighter', :ancestry => 'Human', :heritage => 'Skilled')
        char = Character[@char.id]
        skill = Pf2e.choice_labels_for(char, 'Skilled Heritage').first

        expect(Global.read_config('pf2e_skills')).to have_key(skill)
        expect(Pf2eSkills.get_skill_prof(char, skill)).to eq 'trained'
        expect(Pf2e.deferred_choice_grants(char, 4)).to eq []
        expect(Pf2e.deferred_choice_grants(char, 5)).to eq [ [ 'Skilled Heritage', skill, { 'raise_skill' => [ skill ] } ] ]

        Pf2eSkills.update_skill_for_char(skill, char, 'expert')

        expect(Pf2e.deferred_choice_grants(Character[char.id], 5)).to eq []
      end

      it "should turn a Skilled human's pick of a skill they already have into a free one" do
        @char = Character.create(:name => "Heritage#{rand(1000000)}")
        builder = AutoBuilder.new(@char)
        builder.build_level_one('Fighter', :ancestry => 'Human', :heritage => 'Skilled', :stop_at_feats => true)
        char = Character[@char.id]
        held = char.skills.to_a.find { |skill| skill.prof_level == 'trained' }.name
        block = Pf2e.find_choice_block(char, 'Skilled Heritage')

        Pf2e.resolve_feat_choice(char, 'Skilled Heritage', block, held, nil)
        char = Character[char.id]

        expect(Pf2e.choice_labels_for(char, 'Skilled Heritage')).to eq [ held ]
        expect(char.pf2_to_assign['open skills']).to include 'open'
      end

      it "should give a Nomadic bassin two languages to choose, and one more with Multilingual" do
        char = built('Bassin', 'Nomadic')
        picked = Array(char.pf2_to_assign['open languages']).size
        intelligence = [ Pf2eAbilities.abilmod(Pf2eAbilities.get_score(char, 'Intelligence')), 0 ].max

        expect(picked).to eq 2 + intelligence

        Pf2e.do_feat_grants(char, Global.read_config('pf2e_feats', 'Multilingual')['grants'], 'Fighter', nil)

        expect(Array(Character[char.id].pf2_to_assign['open languages']).size).to eq picked + 3
      end

      it "should give a Fey-Touched gnome a primal cantrip that a daily choice may change" do
        grant = Pf2emagic::Entries.innate_grants(built('Gnome', 'Fey-Touched').magic).first

        expect(grant).to include('tradition' => 'primal', 'daily' => 'feytouched')
      end
    end
  end
end
