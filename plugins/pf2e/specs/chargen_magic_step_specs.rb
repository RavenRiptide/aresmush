require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Spells and a divine font through `ChargenStep`: `addspell` and `cg/font` print what they always have and
    # refuse in the same words, each pick is one journal step named in words, and the runner hands back the
    # same messages with no client. A font a level owes is still chosen during that level-up.
    describe "chargen magic picks", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @chars = []
      end

      after(:each) { @chars.each(&:delete) }

      def reread
        Character[@char.id]
      end

      def run(text)
        @builder.clear
        @builder.run(text)
        @char = reread
      end

      def labels
        DraftJournal.steps(reread).map(&:action)
      end

      # A level 1 character of the class standing at step 4, every pick there still open.
      def to_feats(charclass, name: charclass, **options)
        @char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << @char
        @builder = AutoBuilder.new(@char)
        @builder.build_level_one(charclass, stop_at_feats: true, **options)
        @char = reread

        expect(@builder.failures).to eq []
        expect(@char.pf2_skills_locked).to be true
      end

      # A spell the class could put in its list at the rank, that it doesn't know yet, by the class's own rule.
      def a_spell(charclass, rank, skip = [])
        level = rank.to_s == '0' ? 'cantrip' : rank.to_s
        tradition = reread.magic.tradition[charclass][0]
        known = known_spells(charclass) + skip

        Pf2emagic.pickable_spells(reread, charclass, level).keys.sort.find do |name|
          details = Pf2emagic.pickable_spells(reread, charclass, level)[name]
          base = details['base_level'].to_i
          Array(details['tradition']).include?(tradition) && !known.include?(name) &&
            (level == 'cantrip' ? base.zero? : base == level.to_i)
        end
      end

      # Every spell the class's list holds, whatever its rank.
      def known_spells(charclass)
        held = Pf2emagic::Entries.known(reread.magic, charclass)
        (held.is_a?(Hash) ? held.values.flatten : Array(held)).map(&:to_s)
      end

      # A common arcane cantrip, for a Fey-Touched gnome's innate spell.
      def an_arcane_cantrip
        Pf2emagic.find_common_spells(reread).keys.sort.find do |name|
          details = Pf2emagic.find_common_spells(reread)[name]
          details['base_level'].to_i.zero? && Array(details['tradition']).include?('arcane') &&
            Array(details['traits']).map(&:downcase).include?('cantrip')
        end
      end

      def said(outcome)
        outcome.messages.map { |message| t(message['key'], **CharState.symbolize(message['args'])) }
      end

      describe "addspell for a class's list" do
        it "should say the spell was added, and put it in the witch's spellbook" do
          to_feats('Witch')
          spell = a_spell('Witch', 0)
          run "addspell witch/0 = #{spell}"

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2emagic.cg_spell_select_ok') ]
          expect(known_spells('Witch')).to include spell
        end

        it "should call a witch's spellbook the familiar's spells, so cg/undo says what it took back" do
          to_feats('Witch')
          spell = a_spell('Witch', 1)
          run "addspell witch/1 = #{spell}"

          expect(labels.last).to eq "added #{spell} to your familiar's spells"

          run "cg/undo"

          expect(@builder.client.successes).to eq [ "Taken back: added #{spell} to your familiar's spells." ]
          expect(known_spells('Witch')).to_not include spell
        end

        it "should name a sorcerer's repertoire, and a spell replaced in it" do
          to_feats('Sorcerer')
          first = a_spell('Sorcerer', 1)
          run "addspell sorcerer/1 = #{first}"

          expect(labels.last).to eq "added #{first} to your repertoire"

          second = a_spell('Sorcerer', 1, [ first ])
          run "addspell sorcerer/1 = #{first}/#{second}"

          expect(@builder.failures).to eq []
          expect(labels.last).to eq "replaced #{first} with #{second} in your repertoire"
        end

        it "should refuse a spell before the basic information is locked in" do
          @char = Character.create(:name => "Early#{rand(1000000)}")
          @chars << @char
          @char.update(:chargen_stage => 4)
          @builder = AutoBuilder.new(@char)
          run "addspell witch/0 = Daze"

          expect(@builder.failures).to eq [ t('pf2e.lock_info_first') ]
        end

        it "should refuse another class's list" do
          to_feats('Witch')
          run "addspell sorcerer/0 = Daze"

          expect(@builder.failures).to eq [ t('pf2emagic.cant_learn_wrong_class', :wrong_class => 'Sorcerer', :correct_class => 'Witch') ]
        end

        it "should refuse a spell it can't find" do
          to_feats('Witch')
          run "addspell witch/0 = Nothing Like It"

          hash = Pf2emagic.pickable_spells(reread, 'Witch', 'cantrip')
          expect(@builder.failures).to eq [ Pf2emagic.no_such_spell_message('Nothing Like It', hash) ]
        end

        it "should refuse an approved character" do
          to_feats('Witch')
          Roles.add_role(reread, 'approved')
          @char = reread
          @builder.instance_variable_set(:@char, @char)
          run "addspell witch/0 = Daze"

          expect(@builder.failures).to eq [ t('pf2e.only_in_chargen') ]
        end

        it "should record nothing for a refused spell" do
          to_feats('Witch')
          before = labels
          run "addspell witch/0 = Nothing Like It"

          expect(labels).to eq before
        end

        it "should hand back with no client what the command prints" do
          to_feats('Witch')
          spell = a_spell('Witch', 0)
          run "addspell witch/0 = #{spell}"
          printed = @builder.client.successes + @builder.client.oocs

          to_feats('Witch', name: 'Quiet')
          result = ChargenStep.run(reread, 'learn_spell', 'class' => 'witch', 'rank' => '0', 'spell' => spell)

          expect(result.outcome.ok?).to be true
          expect(said(result.outcome)).to eq printed
        end
      end

      describe "addspell for an innate spell" do
        before(:each) { to_feats('Witch', ancestry: 'Gnome', heritage: 'Fey-Touched') }

        it "should say the spell was added, and name the step in words" do
          spell = an_arcane_cantrip
          run "addspell innate/0 = #{spell}"

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2emagic.cg_spell_select_ok') ]
          expect(labels.last).to eq "chose #{spell} as an innate spell"

          run "cg/undo"

          expect(@builder.client.successes).to eq [ "Taken back: chose #{spell} as an innate spell." ]
        end

        it "should refuse a spell it can't find, in its own words" do
          run "addspell innate/0 = Nothing Like It"

          expect(@builder.failures).to eq [ t('pf2emagic.innate_no_such_spell') ]
        end

        it "should hand back with no client what the command prints" do
          spell = an_arcane_cantrip
          run "addspell innate/0 = #{spell}"
          printed = @builder.client.successes + @builder.client.oocs

          to_feats('Witch', name: 'Quiet', ancestry: 'Gnome', heritage: 'Fey-Touched')
          result = ChargenStep.run(reread, 'learn_innate_spell', 'rank' => '0', 'spell' => spell)

          expect(said(result.outcome)).to eq printed
        end
      end

      describe "addspell for a makeshift staff" do
        before(:each) do
          to_feats('Wizard', option: 'Staff Nexus')
          @cantrip = a_spell('Wizard', 0)
          run "addspell wizard/0 = #{@cantrip}"
          expect(@builder.failures).to eq []
        end

        it "should say what the staff now holds, and name the step in words" do
          run "addspell makeshift/cantrip = #{@cantrip}"

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2e.staff_makeshift_picked', :spell => @cantrip, :slot => 'cantrip') ]
          expect(labels.last).to eq "chose #{@cantrip} as your makeshift staff's cantrip"
        end

        it "should refuse a spell outside the spellbook in its own words" do
          other = a_spell('Wizard', 0, [ @cantrip ])
          run "addspell makeshift/cantrip = #{other}"

          expect(@builder.failures.size).to eq 1
          expect(Staves.makeshift_picks(reread)).to be_empty
        end
      end

      describe "cg/font" do
        before(:each) { to_feats('Cleric', name: 'Font', deity: 'Angoron') }

        it "should print what choosing the font always has, and name the step in words" do
          fonts = reread.pf2_to_assign['divine font']
          expect(fonts).to be_a(Array)

          run "dfont #{fonts.first}"

          expect(@builder.failures).to eq []
          expect(reread.magic.divine_font).to eq fonts.first
          expect(labels.last).to eq "chose #{Pf2e.pretty_string(fonts.first)} as your divine font"

          run "cg/undo"

          expect(@builder.client.successes).to eq [ "Taken back: chose #{Pf2e.pretty_string(fonts.first)} as your divine font." ]
          expect(reread.pf2_to_assign['divine font']).to eq fonts
        end

        it "should hand back with no client what the command prints" do
          font = reread.pf2_to_assign['divine font'].first
          run "dfont #{font}"
          printed = @builder.client.successes + @builder.client.oocs

          to_feats('Cleric', name: 'Quiet', deity: 'Angoron')
          result = ChargenStep.run(reread, 'choose_divine_font', 'font' => font)

          expect(said(result.outcome)).to eq printed
        end

        it "should refuse an approved character no level owes a font" do
          Roles.add_role(reread, 'approved')
          @char = reread
          @builder.instance_variable_set(:@char, @char)
          run "dfont heal"

          expect(@builder.failures).to eq [ t('pf2e.only_in_chargen') ]
        end
      end

      # A level can open a font too, and the command that fills it is reachable then.
      describe "a font a level owes" do
        before(:each) do
          @char = Character.create(:name => "Owed#{rand(1000000)}")
          @chars << @char
          @builder = AutoBuilder.new(@char)
          @builder.build_level_one('Cleric')

          Roles.add_role(reread, 'approved')
          Ledger.commit_chargen!(reread)
          @char = reread
          @builder.instance_variable_set(:@char, @char)

          Pf2e.award_xp(@char, 1000, 'spec', 'level')
          run 'advance'
          @char.update(:pf2_to_assign => (reread.pf2_to_assign || {}).merge('divine font' => %w{heal harm}))
          @char = reread
          @builder.instance_variable_set(:@char, @char)
        end

        it "should take the font during the level-up, and say what advance/undo took back" do
          run 'dfont harm'

          expect(@builder.failures).to eq []
          expect(labels.last).to eq 'chose Harm as your divine font'

          run 'advance/undo'

          expect(@builder.client.successes).to eq [ 'Taken back: chose Harm as your divine font.' ]
        end
      end
    end
  end
end
