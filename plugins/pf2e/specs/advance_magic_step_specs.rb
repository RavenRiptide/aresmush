require "plugin_test_loader"
require_relative "support/auto_builder"
require_relative "support/advance_web_driver"

module AresMUSH
  module Pf2e

    # `advance/spell`, `advance/swapspell`, and `advance/archetype` through `ChargenStep`: each prints what it always
    # has, in the same order and kind of line, and refuses in the same words, except that `advance/archetype` with no
    # level open says so as the other advance commands do. Each pick is one journal step named in words, and the
    # runner hands back the same lines with no client.
    describe "spell and archetype picks through the step runner", :dbtest => true do
      include AdvanceWebDriver

      # Every line a command sends, in order, with the kind of line it was.
      class MagicStepTranscript
        attr_reader :lines

        def initialize; @lines = []; end
        def logged_in?; true; end
        def screen_reader; false; end
        def char; nil; end
        def width; 80; end
        def to_s; "MagicStepTranscript"; end
        def emit_success(msg); @lines << [ :success, msg.to_s ]; end
        def emit_failure(msg); @lines << [ :failure, msg.to_s ]; end
        def emit_ooc(msg); @lines << [ :ooc, msg.to_s ]; end
        def emit(msg); @lines << [ :plain, msg.to_s ]; end
      end

      # What the commands printed before they went through the runner.
      ANIMAL_SAID = [
        [ :ooc, "You need to choose a Animal Instinct for your Barbarian Archetype Animal specialty. Options: Ape, Bear, Bull, Cat, Deer, Frog, Shark, Snake, Wolf" ],
        [ :success, "You have selected Animal as your archetype specialty." ]
      ].freeze
      BEAR_SAID = [ [ :success, "You have selected Bear for your Animal specialty." ] ].freeze
      FURY_SAID = [ [ :success, "You have selected Fury as your archetype specialty." ] ].freeze
      NO_SUCH_SPECIALTY = "That is not a valid specialty for Barbarian Archetype. Valid options are: Animal, Dragon, Fury, Giant, Spirit, Superstition".freeze
      NO_DEITY_NEEDED = "You do not need to assign an archetype deity.".freeze
      NOT_AN_ASSIGNMENT = "Not a valid option. Valid options for archetype assignment: specialty, specialtychoice, key ability, sanctification, deity.".freeze
      SANCTIFICATION_FIRST = "You must choose your archetype deity before setting sanctification.".freeze

      before(:each) { set_up_web }
      after(:each) { @chars.each(&:delete) }

      # What one command printed, with the kind of each line.
      def said(text)
        client = MagicStepTranscript.new
        cmd = Command.new(text)
        handler = AutoBuilder::PLUGINS.lazy.map { |name| (AresMUSH.const_get(name).get_cmd_handler(client, cmd, fresh) rescue nil) }.find { |h| h }
        raise "no handler for #{text}" unless handler

        handler.new(client, cmd, fresh).on_command
        client.lines
      end

      # What the runner handed back, as the lines a command would print from it.
      def lines_of(outcome)
        return [ [ :failure, t(outcome.key, **CharState.symbolize(outcome.args)) ] ] if outcome.err?

        kinds = { nil => :success, 'ooc' => :ooc, 'plain' => :plain, 'failure' => :failure }
        outcome.messages.map { |message| [ kinds.fetch(message['type']), t(message['key'], **CharState.symbolize(message['args'])) ] }
      end

      def run(action, args)
        ChargenStep.run(fresh, action, args).outcome
      end

      def labels
        DraftJournal.steps(fresh).map(&:action)
      end

      def added(spell, list)
        [ [ :success, t('pf2e.add_ok', :item => spell, :list => list) ] ]
      end

      # Spells of the rank the class may learn and doesn't know, as `advance/spell` judges them.
      def learnable(charclass, rank, count, old = nil)
        char = fresh
        known = Pf2emagic::Entries.known_lists(char)[charclass].to_h.values.flatten.map(&:downcase)

        Pf2emagic.pickable_spells(char, charclass, rank).keys.sort.select do |name|
          !known.include?(name.downcase) && !Pf2emagic.check_spell(char, charclass, rank, name, true, old).is_a?(String)
        end.first(count)
      end

      describe "before a level-up starts" do
        before(:each) { built('Fighter', 1) }

        it "should refuse each command as the other advance commands do" do
          [ 'advance/spell repertoire/1=Fear', 'advance/swapspell repertoire/1=Fear/Alarm', 'advance/archetype specialty=Fury' ].each do |text|
            expect(said(text)).to eq([ [ :failure, t('pf2e.not_advancing') ] ]), text
          end
        end

        it "should refuse each row with no client" do
          [ [ 'advance_spell', { 'type' => 'repertoire', 'rank' => '1', 'spell' => 'Fear' } ],
            [ 'swap_spell', { 'type' => 'repertoire', 'rank' => '1', 'old' => 'Fear', 'new' => 'Alarm' } ],
            [ 'advance_archetype', { 'type' => 'specialty', 'value' => 'Fury' } ] ].each do |action, args|
            expect(run(action, args).code).to eq(:not_advancing), action
          end
        end
      end

      # A sorcerer's level 2 gives one 1st-rank spell for the repertoire, and the swap every level allows.
      describe "a sorcerer's repertoire at level 2" do
        before(:each) do
          built('Sorcerer', 1)
          said('advance')
          @first, @second = learnable('Sorcerer', '1', 2)
        end

        it "should say the spell was added" do
          expect(said("advance/spell repertoire/1=#{@first}")).to eq added(@first, 'repertoire')
        end

        it "should name the step in words, so advance/undo says what it took back" do
          said("advance/spell repertoire/1=#{@first}")

          expect(labels).to eq [ "added #{@first} to your repertoire" ]
          expect(said('advance/undo').first).to eq [ :success, "Taken back: added #{@first} to your repertoire." ]
          expect(fresh.pf2_to_assign['repertoire']['1']).to eq [ 'open' ]
        end

        it "should name a replacement in words" do
          said("advance/spell repertoire/1=#{@first}")

          expect(said("advance/spell repertoire/1=#{@first}/#{@second}")).to eq added(@second, 'repertoire')
          expect(labels.last).to eq "replaced #{@first} with #{@second} in your repertoire"
        end

        it "should refuse a rank the level gives no spell at" do
          expect(said("advance/spell repertoire/3=#{@first}")).to eq [ [ :failure, t('pf2e.adv_no_spell_slots_level', :type => 'repertoire', :level => '3') ] ]
        end

        it "should refuse a spell the character knows" do
          known = Array(fresh.magic.repertoire['Sorcerer']['1']).first

          expect(said("advance/spell repertoire/1=#{known}")).to eq [ [ :failure, t('pf2emagic.spell_already_in_repertoire') ] ]
          expect(labels).to eq []
        end

        it "should refuse a second spell when the rank is full" do
          said("advance/spell repertoire/1=#{@first}")

          expect(said("advance/spell repertoire/1=#{@second}")).to eq [ [ :failure, t('pf2e.no_free', :element => Slots.describe('repertoire')) ] ]
        end

        it "should hand back with no client what the command prints" do
          outcome = run('advance_spell', 'type' => 'repertoire', 'rank' => '1', 'spell' => @first.downcase)

          expect(lines_of(outcome)).to eq added(@first, 'repertoire')
          expect(labels).to eq [ "added #{@first} to your repertoire" ]
        end

        describe "the spell swap" do
          before(:each) do
            specialty = Global.read_config('pf2e_specialty', 'Sorcerer', fresh.pf2_base_info['specialize'])
            locked = Advancement::Repertoire.granted(specialty, fresh.pf2_level).map(&:downcase)
            @old = Array(fresh.magic.repertoire['Sorcerer']['1']).find { |spell| !locked.include?(spell.downcase) }
            @new = learnable('Sorcerer', '1', 1, @old).first
          end

          it "should say what it swapped" do
            expect(said("advance/swapspell repertoire/1=#{@old}/#{@new}")).to eq [ [ :success, t('pf2e.swapspell_ok', :old => @old, :new => @new, :level => '1') ] ]
          end

          it "should name the step in words" do
            said("advance/swapspell repertoire/1=#{@old}/#{@new}")

            expect(labels).to eq [ "swapped #{@old} for #{@new} in your repertoire" ]
            expect(said('advance/undo').first).to eq [ :success, "Taken back: swapped #{@old} for #{@new} in your repertoire." ]
            expect(fresh.pf2_advancement['repertoire_swap']).to be_nil
          end

          it "should refuse a second swap" do
            said("advance/swapspell repertoire/1=#{@old}/#{@new}")

            expect(said("advance/swapspell repertoire/1=#{@old}/#{@new}")).to eq [ [ :failure, t('pf2e.swapspell_limit') ] ]
          end

          it "should refuse a list other than the repertoire" do
            expect(said("advance/swapspell spellbook/1=#{@old}/#{@new}")).to eq [ [ :failure, t('pf2e.swapspell_repertoire_only') ] ]
          end

          it "should refuse a spell it can't find" do
            expect(said("advance/swapspell repertoire/1=Nothing Like It/#{@new}")).to eq [ [ :failure, t('pf2emagic.no_such_spell') ] ]
          end

          it "should hand back with no client what the command prints" do
            outcome = run('swap_spell', 'type' => 'repertoire', 'rank' => '1', 'old' => @old, 'new' => @new)

            expect(lines_of(outcome)).to eq [ [ :success, t('pf2e.swapspell_ok', :old => @old, :new => @new, :level => '1') ] ]
            expect(labels).to eq [ "swapped #{@old} for #{@new} in your repertoire" ]
          end
        end
      end

      # Level 3 gives a sorcerer signature spells at 1st and 2nd rank.
      describe "a sorcerer's signature spell at level 3" do
        before(:each) do
          built('Sorcerer', 2)
          said('advance')
          @known = Array(fresh.magic.repertoire['Sorcerer']['1']).first
        end

        it "should say the spell was added, and name the step in words" do
          expect(said("advance/spell signature/1=#{@known}")).to eq added(@known, 'signature')
          expect(labels).to eq [ "chose #{@known} as a signature spell" ]
        end

        it "should refuse a spell it can't find" do
          refused = Pf2emagic.no_such_spell_message('Nothing Like It', Global.read_config('pf2e_spells'))

          expect(said('advance/spell signature/1=Nothing Like It')).to eq [ [ :failure, refused ] ]
        end
      end

      # A spell paid for by a slot of no fixed rank, kept for an archetype.
      describe "an archetype's lists" do
        before(:each) do
          @char = make('ArchCast')
          @char.update(:pf2_base_info => { 'charclass' => 'Fighter', 'ancestry' => 'Human' }, :pf2_level => 11, :advancing => true,
                       :pf2_archetypeinfo => { 'archetype1' => 'Sorcerer Archetype' })
          @magic = PF2Magic.create(:character => @char, :tradition => { 'Sorcerer Archetype' => [ 'occult', 'trained' ] },
                                   :spell_abil => { 'Sorcerer Archetype' => 'Charisma' },
                                   :spells_per_day => { 'Sorcerer Archetype' => { '1' => 1, '2' => 1 } },
                                   :repertoire => { 'Sorcerer Archetype' => { '2' => [ 'Darkness' ] } })
          @char.update(:magic => @magic, :pf2_to_assign => { 'signature' => { 'Sorcerer Archetype' => { 'any' => [ 'open' ] } } })
        end

        after(:each) { @magic.delete }

        it "should designate a signature through the any-rank slot, and name the step in words" do
          expect(said('advance/spell signature/sorcerer archetype/2=Darkness')).to eq added('Darkness', 'signature')
          expect(labels).to eq [ 'chose Darkness as a signature spell' ]
        end

        it "should refuse a cantrip through the any-rank slot" do
          expect(said('advance/spell signature/sorcerer archetype/cantrip=Daze')).to eq [ [ :failure, t('pf2e.adv_any_rank_cantrip') ] ]
        end

        it "should name an archetype's list in the step" do
          fresh.update(:pf2_to_assign => { 'repertoire' => { 'Sorcerer Archetype' => { '1' => [ 'open' ] } } })
          spell = learnable('Sorcerer Archetype', '1', 1).first

          expect(said("advance/spell repertoire/sorcerer archetype/1=#{spell}")).to eq added(spell, 'repertoire')
          expect(labels).to eq [ "added #{spell} to your Sorcerer Archetype repertoire" ]
        end
      end

      # The grant an innate spell fills, recorded in the draft until the level is done.
      describe "an innate spell" do
        before(:each) do
          @char = make('Innate')
          @magic = PF2Magic.create(:character => @char)
          @char.update(:magic => @magic, :pf2_level => 4, :advancing => true,
                       :pf2_base_info => { 'charclass' => 'Fighter', 'ancestry' => 'Human' },
                       :pf2_to_assign => { 'innate' => { 'cantrip' => [ 'open' ] } },
                       :pf2_advancement => { 'magic_stats' => { 'innate_spell' => { 'name' => 'open', 'level' => 'cantrip', 'tradition' => 'divine' } } })

          @cantrip = Pf2emagic.find_common_spells.select do |_name, details|
            Array(details['tradition']).any? { |one| one.to_s.casecmp?('divine') } && Array(details['traits']).any? { |one| one.to_s.casecmp?('cantrip') }
          end.keys.min
        end

        after(:each) { @magic.delete }

        it "should say the spell was added, and name the step in words" do
          expect(said("advance/spell innate/cantrip=#{@cantrip}")).to eq added(@cantrip, 'innate spells')
          expect(labels).to eq [ "chose #{@cantrip} as an innate spell" ]
          expect(said('advance/undo').first).to eq [ :success, "Taken back: chose #{@cantrip} as an innate spell." ]
        end

        it "should refuse a spell it can't find" do
          expect(said('advance/spell innate/cantrip=Nothing Like It')).to eq [ [ :failure, t('pf2emagic.innate_no_such_spell') ] ]
          expect(labels).to eq []
        end

        it "should hand back with no client what the command prints" do
          outcome = run('advance_spell', 'type' => 'innate', 'rank' => 'cantrip', 'spell' => @cantrip)

          expect(lines_of(outcome)).to eq added(@cantrip, 'innate spells')
        end
      end

      describe "an archetype's picks" do
        before(:each) do
          built('Fighter', 1)
          score('Strength' => 16, 'Constitution' => 14, 'Wisdom' => 14, 'Charisma' => 14)
          said('advance')
        end

        describe "after Barbarian Dedication" do
          before(:each) { said('advance/feat charclass=Barbarian Dedication') }

          it "should say what it settled, in the order it always has" do
            expect(said('advance/archetype specialty=fury')).to eq FURY_SAID
          end

          it "should say what a specialty opens, then settle its choice" do
            expect(said('advance/archetype specialty=Animal')).to eq ANIMAL_SAID
            expect(said('advance/archetype specialtychoice=bear')).to eq BEAR_SAID
          end

          it "should name each step in words" do
            said('advance/archetype specialty=Animal')
            said('advance/archetype specialtychoice=bear')

            expect(labels).to eq [ 'selected Barbarian Dedication as your class feat', 'chose Animal as your Barbarian Archetype specialty',
                                   'chose Bear for your Animal specialty' ]
            expect(said('advance/undo').first).to eq [ :success, 'Taken back: chose Bear for your Animal specialty.' ]
          end

          it "should refuse in the words it always has" do
            expect(said('advance/archetype specialty=Nothing')).to eq [ [ :failure, NO_SUCH_SPECIALTY ] ]
            expect(said('advance/archetype deity=Nothing')).to eq [ [ :failure, NO_DEITY_NEEDED ] ]
            expect(said('advance/archetype bogus=Nothing')).to eq [ [ :failure, NOT_AN_ASSIGNMENT ] ]
            expect(labels).to eq [ 'selected Barbarian Dedication as your class feat' ]
          end

          it "should hand back with no client what the command prints" do
            expect(lines_of(run('advance_archetype', 'type' => 'specialty', 'value' => 'fury'))).to eq FURY_SAID
            expect(labels.last).to eq 'chose Fury as your Barbarian Archetype specialty'
          end
        end

        it "should ask a cleric's deity before their sanctification" do
          said('advance/feat charclass=Cleric Dedication')

          expect(said('advance/archetype sanctification=holy')).to eq [ [ :failure, SANCTIFICATION_FIRST ] ]
        end

        # Each cause asks for an alignment, and the built fighter's fits none.
        describe "after Champion Dedication" do
          before(:each) do
            fresh.update(:pf2_faith => (fresh.pf2_faith || {}).merge('alignment' => 'OL'))
            said('advance/feat charclass=Champion Dedication')
          end

          def accepted(type)
            ArchetypePicksSpec.first_accepted(CharState.of(fresh), type)
          end

          it "should name a deity, a sanctification, a key attribute, and a cause in words" do
            cause = accepted('specialty')
            said("advance/archetype specialty=#{cause}")
            deity = accepted('deity')
            said("advance/archetype deity=#{deity}")
            sanctification = accepted('sanctification')
            said("advance/archetype sanctification=#{sanctification}")
            said('advance/archetype key ability=strength')

            expect([ cause, deity, sanctification ]).to all(be_present)
            expect(labels.drop(1)).to eq [ "chose #{cause} as your Champion Archetype specialty", "chose #{deity} as your Champion Archetype deity",
                                           "chose #{sanctification} as your sanctification", 'chose Strength as your Champion Archetype key attribute' ]
          end
        end
      end
    end

    # The first option an archetype pick accepts, by asking the pick itself.
    module ArchetypePicksSpec
      def self.first_accepted(state, type)
        options = Advancement::ArchetypePicks::PICKS[type]['options'].call(Advancement::ArchetypePicks.context(state, nil))

        Array(options).sort.find { |option| Advancement::ArchetypePicks.set(state, type, option).ok? }
      end
    end
  end
end
