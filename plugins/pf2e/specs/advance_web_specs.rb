require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # The portal's Level Advancement tab: who may see it, when the profile draws it, and what `pf2AdvanceState`
    # says for a character who is ready, blocked, or in the middle of a level.
    describe "the Level Advancement tab on the portal", :dbtest => true do

      class AdvanceWebTranscript
        attr_reader :lines
        def initialize; @lines = []; end
        def logged_in?; true; end
        def screen_reader; false; end
        def char; nil; end
        def width; 80; end
        def to_s; "AdvanceWebTranscript"; end
        def emit_success(msg); @lines << msg.to_s; end
        def emit_failure(msg); @lines << msg.to_s; end
        def emit_ooc(msg); @lines << msg.to_s; end
        def emit(msg); @lines << msg.to_s; end
      end

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)
        allow(Website).to receive(:check_login).and_return(nil)

        @chars = []
      end

      after(:each) { @chars.each(&:delete) }

      def fresh
        Character[@char.id]
      end

      def make(name)
        found = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << found
        found
      end

      # An approved level 1 fighter with 3,000 XP, who can take Barbarian Dedication.
      def fighter
        @char = make("AdvWeb")
        builder = AutoBuilder.new(@char)
        builder.build_level_one('Fighter')
        builder.advance_to(1)

        Ledger.write(fresh, :source_type => 'staff', :source_ref => 'spec', :effective_level => nil) do |txn|
          txn.grant('set_ability_score', 'ability' => 'Strength', 'to' => 16)
          txn.grant('set_ability_score', 'ability' => 'Constitution', 'to' => 14)
        end

        fresh
      end

      def say(text)
        client = AdvanceWebTranscript.new
        cmd = Command.new(text)
        handler = AutoBuilder::PLUGINS.lazy.map { |name| (AresMUSH.const_get(name).get_cmd_handler(client, cmd, fresh) rescue nil) }.find { |h| h }

        raise "no handler for #{text}" unless handler

        handler.new(client, cmd, fresh).on_command
        client.lines
      end

      def state(viewer: nil, id: nil)
        request = double(:args => { 'id' => id || @char.id }, :enactor => viewer || fresh)
        PF2AdvanceStateHandler.new.handle(request)
      end

      def plain(text)
        AnsiFormatter.strip_ansi(MushFormatter.format(text.to_s)).strip
      end

      describe "who may see it" do
        before(:each) { fighter }

        it "should refuse a character that doesn't exist" do
          expect(state(id: 'nobody')).to eq(error: t('pf2e.profile_sheet_not_found'))
        end

        it "should refuse anyone but the character" do
          expect(state(viewer: make("Other"))).to eq(error: t('dispatcher.not_allowed'))
        end

        it "should refuse an admin, even one looking at an approved character" do
          admin = make("Admin")
          allow_any_instance_of(Character).to receive(:is_admin?) { |one| one.id == admin.id }

          expect(state(viewer: admin)).to eq(error: t('dispatcher.not_allowed'))
          expect(state(viewer: admin, id: admin.id)).to eq(error: t('pf2e.admin_no_sheet'))
        end

        it "should refuse a character who isn't approved" do
          unapproved = make("Unapproved")

          expect(state(viewer: unapproved, id: unapproved.id)).to eq(error: t('pf2e.profile_sheet_none', :name => unapproved.name))
        end
      end

      describe "a character ready to start" do
        before(:each) { fighter }

        it "should say they can gain level 2" do
          view = state

          expect(view[:state]).to eq 'ready'
          expect(view[:level]).to eq 2
          expect(view[:charclass]).to eq 'Fighter'
          expect(view[:intro]).to eq [
            "You have 3,000 XP, so your character can start advancing to level 2. Gaining a level costs 1,000 XP, which is deducted from your XP total when you finish the level."
          ]
          expect(view[:reason]).to be_nil
          expect(view[:chosen]).to be_nil
        end
      end

      describe "a character who can't start" do
        before(:each) { fighter }

        it "should give an active encounter as the reason" do
          allow(PF2Encounter).to receive(:in_active_encounter?).and_return(true)

          view = state

          expect(view[:state]).to eq 'blocked'
          expect(view[:reason]).to eq "You can't advance to level 2 while your character is in an active encounter. You can start level advancement once the encounter ends."
          expect(view[:intro]).to eq []
        end

        it "should give a familiar awaiting approval as the reason" do
          allow(Familiar).to receive(:awaiting_approval?).and_return(true)

          view = state

          expect(view[:state]).to eq 'blocked'
          expect(view[:reason]).to eq "Your familiar is awaiting staff approval, so you can't advance to level 2 yet. You can start level advancement once staff approve your familiar."
        end

        it "should say how much XP the next level takes" do
          Pf2e.award_xp(fresh, -fresh.pf2_xp, 'spec', 'spend it all')

          expect(state[:reason]).to eq "Your character needs 1,000 XP to start advancing to level 2. You have 0 XP."
        end

        it "should stay at the highest level, whatever the XP" do
          fresh.update(:pf2_level => 20)

          expect(state).to include(state: 'blocked', level: 20, intro: [], reason: "Your character is level 20, the highest level in this game.")

          Pf2e.award_xp(fresh, -fresh.pf2_xp, 'spec', 'spend it all')
          expect(state[:reason]).to eq "Your character is level 20, the highest level in this game."
        end
      end

      describe "a character in the middle of a level" do
        before(:each) do
          fighter
          say('advance')
          say('advance/feat charclass=Barbarian Dedication')
        end

        it "should say the level is in progress" do
          view = state

          expect(view[:state]).to eq 'advancing'
          expect(view[:intro]).to eq [ "#{@char.name} is gaining level 2 as a fighter. Your sheet changes when you finish the level." ]
        end

        it "should show the feat chosen and the archetype it starts, in groups as chargen shows them" do
          chosen = state[:chosen]
          group = lambda { |heading| chosen.find { |found| found[:heading] == heading } }

          expect(group.call('Feats')[:rows]).to eq [ { label: 'Class', items: [ { name: 'Barbarian Dedication', kind: 'feat' } ] } ]
          expect(group.call('Archetype')[:rows]).to include({ label: 'Archetype', text: 'Barbarian Archetype' },
                                                            { label: 'Features', items: [ { name: 'Rage', kind: 'archetype_features' } ] })
          class_dc = group.call('When You Finish This Level')[:tables].find { |table| table[:caption] == 'Barbarian Archetype Class DC' }
          expect(class_dc[:rows]).to include(label: 'Proficiency', text: 'Trained')
        end

        it "should list each thing the review says is left, in the tab's own words, and not be finished" do
          view = state

          expect(view[:left].size).to eq Pf2e.advancement_messages(fresh).size
          expect(view[:left]).to include("Choose your skill feat.", "Choose your archetype specialty.")
          expect(view[:finished]).to be false
        end

        it "should still draw the review screen with the feat under Options So Far" do
          review = PF2AdvanceReviewTemplate.new(fresh, AdvanceWebTranscript.new).render

          expect(review).to include "Barbarian Dedication"
          expect(review).to include "Options So Far"
        end

        it "should show the tab whatever the XP, until the level is done" do
          Pf2e.award_xp(fresh, -fresh.pf2_xp, 'spec', 'spend it all')

          expect(ProfileSheet.flags(fresh, fresh)[:advance]).to be true
        end
      end

      describe "the profile's flag" do
        before(:each) { fighter }

        it "should draw the tab for the character with the XP" do
          expect(ProfileSheet.flags(fresh, fresh)[:advance]).to be true
        end

        it "should not draw it for anyone else" do
          expect(ProfileSheet.flags(fresh, make("Viewer"))[:advance]).to be false
        end

        it "should not draw it below the cost of a level" do
          Pf2e.award_xp(fresh, -(fresh.pf2_xp - ADVANCEMENT_XP_COST + 1), 'spec', 'spend most of it')

          expect(ProfileSheet.flags(fresh, fresh)[:advance]).to be false
        end
      end
    end
  end
end
