require "plugin_test_loader"
require_relative "../../pf2e/specs/support/auto_builder"

module AresMUSH
  module Pf2emagic

    # Preparing a spell reaches the tradition check for every prepared caster, so the check has to
    # read the class's tradition.
    describe "preparing a spell", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @char = Character.create(:name => "Prepare#{rand(1000000)}")
        @magic = PF2Magic.create(:character => @char,
                                 :tradition => { 'Cleric' => [ 'divine', 'trained' ] },
                                 :spell_abil => { 'Cleric' => 'Wisdom' },
                                 :spells_per_day => { 'Cleric' => { '1' => 2 } })
        @char.update(:magic => @magic, :pf2_base_info => { 'charclass' => 'Cleric' }, :pf2_level => 1)
      end

      after(:each) do
        @magic.delete if @magic
        @char.delete if @char
      end

      it "should prepare a spell of the class's tradition" do
        result = Pf2emagic.prepare_spell('Fear', Character[@char.id], 'Cleric', '1')

        expect(result).to be_a Hash
        expect(PF2Magic[@magic.id].spells_prepared['Cleric']['1']).to eq [ 'Fear' ]
      end

      # A Cleric keeps no spellbook, so `prepared` is where they see their slots before filling any.
      it "should show a Cleric with nothing prepared their slots with prepared" do
        @magic.update(:spells_per_day => { 'Cleric' => { 'cantrip' => 5, '1' => 2 } })
        @char.update(:is_approved => true)

        shown = []
        client = double('client', :screen_reader => false)
        allow(client).to receive(:emit) { |message| shown << message }
        allow(client).to receive(:emit_failure) { |message| shown << "FAILURE: #{message}" }

        PF2DisplayPreparedCmd.new(client, Command.new('prepared'), Character[@char.id]).handle

        expect(shown.join).not_to include 'FAILURE'
        expect(shown.join).to include('Cantrip (5 slots)', '1st-rank (2 slots)', t('pf2emagic.prepared_rank_empty'))
      end

      it "should show a Cleric how many of their divine font slots they've filled" do
        @magic.update(:divine_font => 'heal', :spells_per_day => { 'Cleric' => { 'cantrip' => 5, '1' => 2 } })
        @char.update(:is_approved => true)
        2.times { expect(Pf2emagic.prepare_spell('Heal', Character[@char.id], 'Cleric', '1')).to be_a Hash }
        expect(Pf2emagic.prepare_spell('Bless', Character[@char.id], 'Cleric', '1')).to be_a Hash

        shown = []
        client = double('client', :screen_reader => false)
        allow(client).to receive(:emit) { |message| shown << message }
        allow(client).to receive(:emit_failure) { |message| shown << "FAILURE: #{message}" }

        PF2DisplayPreparedCmd.new(client, Command.new('prepared'), Character[@char.id]).handle

        expect(shown.join).to include('1st-rank (2 slots + 4 divine font slots)', 'Any spell (1 of 2): Bless',
                                      'Divine font (2 of 4): Heal, Heal')
      end

      it "should refuse a spell off the class's tradition" do
        result = Pf2emagic.prepare_spell('Force Barrage', Character[@char.id], 'Cleric', '1')

        expect(result).to eq t('pf2emagic.cant_prepare_trad', :cc => 'Cleric')
      end

      describe "several spells in one command" do
        before(:each) { Roles.add_role(@char, 'approved') }

        def run(line, command = PF2PrepareSpellCmd)
          client = Pf2e::AutoBuilder::CaptureClient.new
          command.new(client, Command.new(line), Character[@char.id]).on_command
          client
        end

        def prepared
          PF2Magic[@magic.id].spells_prepared.dig('Cleric', '1')
        end

        # No spell in the list has a comma in its name yet, so this one stands in for one.
        it "should split at commas, keeping a spell whose name has commas together" do
          spells = Global.read_config('pf2e_spells').merge('Hop, Skip, Jump' => {})
          allow(Global).to receive(:read_config).and_call_original
          allow(Global).to receive(:read_config).with('pf2e_spells').and_return(spells)

          expect(Pf2emagic.spell_names_in('fear, Hop, Skip, Jump,heal')).to eq [ 'fear', 'Hop, Skip, Jump', 'heal' ]
          expect(Pf2emagic.spell_names_in('hop, skip')).to eq [ 'hop', 'skip' ]
          expect(Pf2emagic.spell_names_in('Fear')).to eq [ 'Fear' ]
          expect(Pf2emagic.spell_names_in(nil)).to eq []
        end

        it "should prepare each one at the rank" do
          client = run('prepare cleric/1=fear, bless')

          expect(client.failures).to be_empty
          expect(client.successes.size).to eq 2
          expect(prepared).to eq [ 'Bless', 'Fear' ]
        end

        it "should prepare the ones that fit, and name the spell each failure is about" do
          client = run('prepare cleric/1=fear, bless, heal')

          expect(prepared).to eq [ 'Bless', 'Fear' ]
          expect(client.failures).to eq [ t('pf2emagic.spell_prepare_one_failed', :name => 'heal',
                                            :error => t('pf2emagic.no_available_slots')) ]
        end

        it "should give one spell's failure as it was" do
          expect(run('prepare cleric/1=force barrage').failures).to eq [ t('pf2emagic.cant_prepare_trad', :cc => 'Cleric') ]
        end

        it "should unprepare each one" do
          run('prepare cleric/1=fear, bless')
          client = run('unprepare cleric/1=fear, bless', PF2UnprepareSpellCmd)

          expect(client.failures).to be_empty
          expect(prepared).to eq []
        end
      end

      # An archetype's slots are kept under its full name, `Druid Archetype`, and a player types it
      # in lower case.
      describe "an archetype's spells" do
        before(:each) do
          Roles.add_role(@char, 'approved')
          @magic.update(:tradition => { 'Druid Archetype' => [ 'primal', 'trained' ] },
                        :spell_abil => { 'Druid Archetype' => 'Wisdom' },
                        :spells_per_day => { 'Druid Archetype' => { 'cantrip' => 2 } })
          @char.update(:pf2_base_info => { 'charclass' => 'Fighter' })
        end

        def run(line, command = PF2PrepareSpellCmd)
          client = Pf2e::AutoBuilder::CaptureClient.new
          command.new(client, Command.new(line), Character[@char.id]).on_command
          client
        end

        def prepared
          PF2Magic[@magic.id].spells_prepared.dig('Druid Archetype', 'cantrip')
        end

        it "should prepare cantrips under the archetype's name" do
          client = run('prepare druid archetype/cantrip=tangle vine, electric arc')

          expect(client.failures).to be_empty
          expect(prepared).to eq [ 'Electric Arc', 'Tangle Vine' ]
        end

        it "should unprepare them" do
          run('prepare druid archetype/cantrip=tangle vine, electric arc')
          client = run('unprepare druid archetype/cantrip=tangle vine', PF2UnprepareSpellCmd)

          expect(client.failures).to be_empty
          expect(prepared).to eq [ 'Electric Arc' ]
        end

        it "should refuse a spell off the archetype's tradition" do
          expect(run('prepare druid archetype/cantrip=divine lance').failures)
            .to eq [ t('pf2emagic.cant_prepare_trad', :cc => 'Druid Archetype') ]
        end

        it "should not take the class's name for the archetype's" do
          expect(run('prepare druid/cantrip=tangle vine').failures)
            .to eq [ t('pf2emagic.not_casting_class', :cc => 'Druid') ]
        end
      end

      # "Your deity grants you additional spells", which a Cleric prepares as if they were on the
      # divine list. A deity grants the spell, so an uncommon one needs nothing else.
      describe "a deity's cleric spells" do
        def worships(deity, ranks = { '1' => 2 })
          @char.update(:pf2_faith => { 'deity' => deity })
          @magic.update(:spells_per_day => { 'Cleric' => ranks })
        end

        it "should prepare one off the divine list" do
          worships('Animus')

          result = Pf2emagic.prepare_spell('Force Barrage', Character[@char.id], 'Cleric', '1')

          expect(result).to be_a Hash
          expect(PF2Magic[@magic.id].spells_prepared['Cleric']['1']).to eq [ 'Force Barrage' ]
        end

        it "should prepare an uncommon one with no spellbook" do
          worships('Thul', '1' => 2, '4' => 1)

          expect(Pf2emagic.prepare_spell('Rewrite Memory', Character[@char.id], 'Cleric', '4')).to be_a Hash
        end

        it "should not prepare one below its own rank" do
          worships('Althea', '1' => 2, '4' => 1)

          expect(Pf2emagic.prepare_spell('Containment', Character[@char.id], 'Cleric', '1'))
            .to eq t('pf2emagic.cant_prepare_level')
        end

        it "should not prepare another deity's" do
          worships('Althea')

          expect(Pf2emagic.prepare_spell('Force Barrage', Character[@char.id], 'Cleric', '1'))
            .to eq t('pf2emagic.cant_prepare_trad', :cc => 'Cleric')
        end

        # A Champion has a deity too, and no cleric spells.
        it "should give them only to a class that says so" do
          worships('Animus')

          expect(Pf2emagic.deity_list_spells(Character[@char.id], 'Champion')).to eq []
          expect(Pf2emagic.deity_list_spells(Character[@char.id], 'Cleric')).to eq [ 'Force Barrage', 'Telepathy', 'Spell Riposte' ]
        end

        it "should list them on the magic display" do
          worships('Animus')

          template = PF2MagicDisplayTemplate.new(Character[@char.id], PF2Magic[@magic.id], double)

          expect(template.format_deity_spells('Cleric')).to include('Force Barrage, Telepathy, Spell Riposte')
        end
      end
    end
  end
end
