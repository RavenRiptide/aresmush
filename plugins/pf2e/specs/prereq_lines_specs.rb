require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # A feat's prerequisites in Archives of Nethys's words. The game's `feat/info` and the portal's feat card
    # both read `prereq_lines`, so the two can't describe a prerequisite differently.
    describe "Pf2e.prereq_lines" do

      before(:each) do
        allow(Global).to receive(:read_config).with('pf2e_specialty').and_return(
          'Druid' => { 'Leaf' => {}, 'Animal' => {} }, 'Barbarian' => { 'Animal' => {}, 'Fury' => {} }, 'Wizard' => { 'Department of Mana Syntaxia' => {} }
        )
        allow(Global).to receive(:read_config).with('pf2e', 'subclass_names').and_return(
          'Druid' => 'Order', 'Barbarian' => 'Instinct', 'Wizard' => 'Arcane School'
        )
      end

      def phrases(prereq, charclasses = [])
        Pf2e.prereq_lines(prereq, charclasses).map(&:last)
      end

      it "should leave the level out" do
        expect(phrases('level' => 4)).to eq []
      end

      it "should write a skill as its rank in it" do
        expect(phrases('skill' => 'Athletics/expert')).to eq [ 'expert in Athletics' ]
      end

      it "should write one rank for several skills that all ask it" do
        expect(phrases('orskill' => [ 'Arcana/trained', 'Nature/trained', 'Religion/trained' ])).to eq [ 'trained in Arcana, Nature, or Religion' ]
      end

      it "should write each skill's own rank when they differ" do
        expect(phrases('orskill' => [ 'Athletics/trained', 'Warfare Lore/expert' ])).to eq [ 'trained in Athletics or expert in Warfare Lore' ]
      end

      it "should write an attribute as its modifier" do
        expect(phrases('ability' => [ 'Strength/14', 'Dexterity/16' ])).to eq [ 'Strength +2', 'Dexterity +3' ]
      end

      it "should give each feat a feat needs its own phrase, and join feats where any will do" do
        expect(phrases('feat' => [ 'Power Attack', 'Sudden Charge' ])).to eq [ 'Power Attack', 'Sudden Charge' ]
        expect(phrases('orfeat' => [ 'Aggressive Block', 'Brutish Shove' ])).to eq [ 'Aggressive Block or Brutish Shove' ]
      end

      it "should name a subclass with its class's word for one" do
        expect(phrases('specialize' => 'leaf')).to eq [ 'leaf order' ]
        expect(phrases('specialize' => [ 'fury', '!leaf' ])).to eq [ 'fury instinct', 'not leaf order' ]
      end

      it "should settle a subclass two classes share by the feat's class" do
        expect(phrases({ 'specialize' => 'animal' }, [ 'Druid' ])).to eq [ 'animal order' ]
        expect(phrases({ 'specialize' => 'animal' }, [ 'Barbarian' ])).to eq [ 'animal instinct' ]
        expect(phrases('specialize' => 'animal')).to eq [ 'animal' ]
      end

      it "should leave a subclass written as a title as it is" do
        expect(phrases('specialize' => 'Department of Mana Syntaxia')).to eq [ 'Department of Mana Syntaxia' ]
      end

      it "should word the rest as Archives of Nethys does" do
        expect(phrases(
          'heritage' => 'Dar', 'orheritage' => [ 'Aesa', 'Niasa' ], 'speed' => 'swim', 'caster' => 'cantrips',
          'innate_tradition' => [ 'arcane', 'occult' ], 'focus_spell' => [ 'Lay on Hands' ], 'divine_font' => [ 'heal', 'harm' ],
          'sanctification' => [ 'holy' ], 'ordeity' => [ 'Navos', 'Animus' ], 'familiar' => true, 'stances' => 2,
          'combat_stats' => 'Reflex/expert', 'recall_skill' => 'trained', 'max_class_hp' => 8,
          'anyskills' => [ 'trained/1', 'expert/2' ], 'tradition_skill' => [ 'Sorcerer Archetype/master' ],
          'repertoire_spell' => [ 'Dispel Magic' ], 'feature' => [ 'Blessed Armament', '!Blessed Shield' ],
          'special' => [ 'Low-Light Vision' ]
        )).to eq [
          'Dar heritage', 'Aesa or Niasa heritage', 'a swim Speed', 'ability to cast cantrips',
          'ability to cast arcane or occult innate spells', 'lay on hands focus spell', 'heal or harm divine font',
          'holy sanctification', 'follower of Navos or Animus', 'a familiar', 'at least 2 stance feats',
          'expert in Reflex saves', 'trained in a skill with the Recall Knowledge action',
          'a class granting no more Hit Points per level than 8 + your Constitution modifier',
          'trained in at least one skill', 'expert in at least 2 skills',
          'master in the skill for the tradition of your sorcerer archetype spells',
          'dispel magic in your spell repertoire', 'Blessed Armament', "you don't have Blessed Shield",
          'low-light vision'
        ]
      end

      it "should have a phrase for every prerequisite the feats use" do
        feats = {}
        %w{ancestry class dedication general skill}.each do |file|
          feats.merge!(YAML.load_file("game/config/pf2e_feat_#{file}.yml")['pf2e_feats'])
        end

        used = feats.values.flat_map { |details| details['prereq'].is_a?(Hash) ? details['prereq'].keys : [] }.uniq

        expect(used - [ 'level' ] - PrereqWords::PHRASES.keys).to eq []
      end

      it "should have no phrases for a feat with no prerequisite hash" do
        expect(Pf2e.prereq_lines(nil)).to eq []
      end

      it "should show feat/info's level and prerequisites on a line each" do
        details = {
          'feat_type' => [ 'General' ],
          'traits' => [ 'general' ],
          'prereq' => { 'level' => 4, 'feat' => [ 'Shield Block' ], 'orskill' => [ 'Arcana/trained', 'Nature/trained' ] },
          'shortdesc' => 'Text.'
        }

        expect(Pf2e.format_feat('Test Feat', details)).to eq(
          "%x172Test Feat%xn%r%r%x229Feat Type:%xn General%r%x229Associated With:%xn Any%r" \
          "%x229Traits:%xn General%r%x229Level:%xn 4%r" \
          "%x229Prerequisites:%xn Shield Block; trained in Arcana or Nature%r" \
          "%x229Description:%xn Text."
        )
      end

      it "should say None for a feat with only a level" do
        details = { 'feat_type' => [ 'General' ], 'traits' => [], 'prereq' => { 'level' => 1 }, 'shortdesc' => 'Text.' }

        expect(Pf2e.format_feat('Test Feat', details)).to include('%x229Prerequisites:%xn None')
      end
    end
  end
end
