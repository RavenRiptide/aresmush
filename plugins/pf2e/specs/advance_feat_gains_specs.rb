require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # What the level's feats give when it's finished, in sentences: a row for each feat.
    describe "AdvanceFeatGains" do

      def gains(grants, adv: {}, choices: {}, ranks: {})
        ladder = %w(untrained trained expert master legendary)
        rank_after = lambda { |skill| ladder[ladder.index(ranks.fetch(skill, 'untrained')) + 1] }

        AdvanceFeatGains.rows(adv.merge('grants' => grants), { 'feat_choices' => choices }, :rank_after => rank_after)
      end

      def said(feat, payload, **options)
        gains({ feat => payload }, **options).map(&:last)
      end

      def stats(value)
        { 'combat_stats' => value }
      end

      describe "skills" do
        it "should say what a lore starts at, then which of the feat's later increases raises it" do
          expect(gains({ 'Additional Lore (Khazad Lore)' => { 'skill' => [ 'Khazad Lore' ] },
                         'Additional Lore (Khazad Lore, level 3)' => { 'raise_skill' => [ 'Khazad Lore' ] } }))
            .to eq [ [ 'Additional Lore', "You become trained in Khazad Lore. Additional Lore's 3rd-level increase then makes you an expert." ] ]
        end

        it "should name every later increase in one sentence, whatever order they're held in" do
          expect(gains({ 'Additional Lore (Khazad Lore, level 7)' => { 'raise_skill' => [ 'Khazad Lore' ] },
                         'Additional Lore (Khazad Lore, level 3)' => { 'raise_skill' => [ 'Khazad Lore' ] },
                         'Additional Lore (Khazad Lore)' => { 'skill' => [ 'Khazad Lore' ] } }).map(&:last))
            .to eq [ "You become trained in Khazad Lore. Additional Lore's 3rd- and 7th-level increases then make you a master." ]
        end

        it "should say only that they're trained before any later increase" do
          expect(said('Additional Lore (Khazad Lore)', { 'skill' => [ 'Khazad Lore' ] })).to eq [ "You become trained in Khazad Lore." ]
        end

        it "should name the increase alone when they already have the feat" do
          expect(said('Additional Lore (Khazad Lore, level 7)', { 'raise_skill' => [ 'Khazad Lore' ] }, :ranks => { 'Khazad Lore' => 'expert' }))
            .to eq [ "Additional Lore's 7th-level increase makes you a master in Khazad Lore." ]
        end

        it "should give each lore its own row" do
          expect(gains({ 'Additional Lore (Khazad Lore)' => { 'skill' => [ 'Khazad Lore' ] }, 'Additional Lore (Sea Lore)' => { 'skill' => [ 'Sea Lore' ] } }))
            .to eq [ [ 'Additional Lore', "You become trained in Khazad Lore." ], [ 'Additional Lore', "You become trained in Sea Lore." ] ]
        end

        it "should say the rank a raised skill reaches, counting this level's own increase, under the feat's whole name" do
          raised = { 'Skill Mastery (Rogue) (Stealth)' => { 'raise_skill' => [ 'Stealth' ] } }

          expect(gains(raised, :ranks => { 'Stealth' => 'expert' })).to eq [ [ 'Skill Mastery (Rogue)', "You become a master in Stealth." ] ]
          expect(gains(raised, :ranks => { 'Stealth' => 'expert' }, :adv => { 'raise skill' => [ 'Stealth' ] }).map(&:last))
            .to eq [ "You become legendary in Stealth." ]
        end
      end

      describe "proficiencies" do
        it "should put each kind in words" do
          expect(said('Monastic Weaponry', stats('weapon_prof' => { 'monk' => 'trained' }))).to eq [ "You become trained in monk weapons." ]
          expect(said('Animal Skin', stats('armor_prof' => { 'unarmored' => 'expert' }))).to eq [ "You become an expert in unarmored defense." ]
          expect(said('Canny Acumen (Fortitude)', stats('saves' => { 'fortitude' => 'expert' }))).to eq [ "You become an expert in Fortitude saves." ]
          expect(said('Master Spotter (Ranger)', stats('perception' => 'master'))).to eq [ "You become a master in Perception." ]
          expect(said('Diverse Weapon Expert', stats('weapon_prof' => { 'simple' => 'expert', 'martial' => 'expert', 'advanced' => 'trained' })))
            .to eq [ "You become an expert in simple and martial weapons. You become trained in advanced weapons." ]
        end

        it "should say what a later increase does to one" do
          expect(gains({ 'Armor Proficiency (Medium)' => stats('armor_prof' => { 'medium' => 'trained' }),
                         'Armor Proficiency (Medium, level 13)' => stats('armor_prof' => { 'medium' => 'expert' }) }))
            .to eq [ [ 'Armor Proficiency', "You become trained in medium armor. Armor Proficiency's 13th-level increase then makes you an expert." ] ]
          expect(said('Martial Experience (level 11)', stats('weapon_prof' => %w(unarmed simple martial advanced).to_h { |one| [ one, 'trained' ] })))
            .to eq [ "Martial Experience's 11th-level increase makes you trained in unarmed attacks and simple, martial, and advanced weapons." ]
        end

        it "should name the weapon chosen, and leave it out when there isn't one" do
          payload = stats('weapon_prof' => { 'martial' => 'trained', 'chosen' => 'trained' })

          expect(said('Weapon Proficiency', payload)).to eq [ "You become trained in martial weapons." ]
          expect(said('Weapon Proficiency', payload, :choices => { 'Weapon Proficiency' => [ 'Sawtooth Saber' ] }))
            .to eq [ "You become trained in martial weapons and Sawtooth Saber." ]
        end

        it "should say what sneak attack deals, and what a later increase raises it to" do
          first = stats('sneak_attack' => '1d4')
          later = stats('sneak_attack' => '1d6')

          expect(said('Sneak Attacker', first)).to eq [ "You gain sneak attack, which deals 1d4 extra damage." ]
          expect(gains({ 'Sneak Attacker' => first, 'Sneak Attacker (level 6)' => later }).map(&:last))
            .to eq [ "You gain sneak attack, which deals 1d4 extra damage. Sneak Attacker's 6th-level increase then raises it to 1d6." ]
          expect(said('Sneak Attacker (level 6)', later)).to eq [ "Sneak Attacker's 6th-level increase raises your sneak attack's extra damage to 1d6." ]
        end
      end

      it "should put senses, features, unarmed attacks, and formulas in words" do
        expect(said('Eyes of Night', { 'special' => [ 'Darkvision' ] })).to eq [ "You gain darkvision." ]
        expect(said("Monk's Flurry", { 'feature' => { 'archetype_features' => [ 'Flurry of Blows' ] } })).to eq [ "You gain Flurry of Blows." ]
        expect(said('Ciith Armaments (Claws)', { 'attack' => { 'Claw' => { 'damage' => '1d6', 'damage_type' => 'S' } } }))
          .to eq [ "You gain an unarmed attack: Claw (1d6 slashing)." ]
        expect(said("Craft Philosopher's Stone", { 'formula' => { 'consumables' => [ "Philosopher's Stone" ] } }))
          .to eq [ "You learn the formula for Philosopher's Stone." ]
      end

      it "should gather a feat's formulas in one row" do
        picks = %w(Acid Frost Glue).to_h { |name| [ "Alchemical Crafting (#{name})", { 'formula' => { 'consumables' => [ name ] } } ] }

        expect(gains(picks)).to eq [ [ 'Alchemical Crafting', "You learn the formulas for Acid, Frost, and Glue." ] ]
      end

      it "should show anything else as a label and value, so nothing goes missing" do
        expect(said('Odd Feat', { 'special' => [ 'Darkvision' ], 'reagents' => { 'daily' => 2 }, 'combat_stats' => { 'class_dc' => 'expert' } }))
          .to eq [ "You gain darkvision. Reagents, Daily: 2. Class Dc: Expert." ]
      end

      it "should be empty when no feat gives anything" do
        expect(AdvanceFeatGains.rows({}, nil, :rank_after => lambda { |_skill| nil })).to eq []
      end

      it "should have words for everything the game's feats can give" do
        payloads = []
        walk = lambda do |node|
          node = node.values if node.is_a?(Hash) && (payloads.concat([ node['grants'] ].grep(Hash) + (node['at_level'].is_a?(Hash) ? node['at_level'].values : [])) || true)
          Array(node).each { |one| walk.call(one) if one.is_a?(Hash) || one.is_a?(Array) }
        end
        walk.call(Global.read_config('pf2e_feats'))

        # An open skill is a pick of its own by the time the draft holds the feat.
        payloads = payloads.map { |one| Array(one['skill']).include?('open') ? one.except("skill") : one }
        kinds = payloads.map { |one| one.slice('skill', 'raise_skill', 'combat_stats', 'special', 'feature', 'attack', 'formula') }.reject(&:empty?)
        expect(kinds.size).to be > 30
        kinds.each do |one|
          text = said('A Feat (level 5)', one).join
          expect(text).not_to match(/: |translation missing/i), "#{one} reads #{text}" unless one['attack']
        end
      end
    end
  end
end
