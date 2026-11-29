require "plugin_test_loader"

module AresMUSH

  # What a property rune does.
  #
  # `etch/property` has always written a list of words onto an item and nothing read it, so a *flaming*
  # rune was decoration. A rune is the one piece of Foundry's mechanics that does not live in their packs
  # - the packs carry it as an item with no rules and the behaviour is a table in their code - so
  # `scripts/import_foundry_runes.py` reads that table into `pf2e_runes.yml` as `rules:` like every other
  # catalogue here, and a rune is a source of effects belonging to the weapon it is etched on.
  describe "property runes", :dbtest => true do

    before(:each) do
      bootstrapper = AresMUSH::Bootstrapper.new
      bootstrapper.config_reader.load_game_config
      bootstrapper.db.load_config

      @char = Character.create(:name => "Rune#{rand(1000000)}")
      @combat = Pf2eCombat.create(:character => @char, :weapon_prof => { 'martial' => 'expert' })
      @char.update(:combat => @combat, :pf2_level => 5, :pf2_conditions => {}, :pf2_traits => [],
                   :pf2_derived => {}, :pf2_feats => {}, :pf2_roll_options => {})
      @abilities = Pf2e::ABILITIES.map { |name|
        Pf2eAbilities.create(:character => @char, :name => name, :base_val => 14)
      }
      @items = []
    end

    after(:each) do
      @items.each(&:delete)
      @abilities.each(&:delete)
      @combat&.delete
      @char&.delete
    end

    def reread
      Character[@char.id]
    end

    def weapon(name = 'Longsword', runes: [], potency: 1)
      info = Global.read_config('pf2e_weapons', name) || raise("no such weapon: #{name}")
      item = Pf2egear.create_item(@char, 'weapons', name, 1, info)
      item.update(:equipped => true,
                  :runes => { 'fundamental' => { 'potency' => potency },
                              'property' => { 'list' => runes } })
      @items << item

      item
    end

    def damage(item, options = [])
      Pf2eCombat.damage_breakdown(reread, item.name, item, false, options)
    end

    describe "the catalogue" do
      it "should have been imported" do
        expect(Global.read_config('pf2e_runes').size).to be > 50
      end

      it "should carry what a flaming rune does, in the rule vocabulary the rest of config uses" do
        rules = Global.read_config('pf2e_runes', 'Flaming', 'rules')

        expect(rules.map { |row| row['key'] }.uniq).to eq [ 'DamageDice' ]
        expect(rules.first['damageType']).to eq 'fire'
      end

      # A weapon rune belongs to the weapon it is etched on, so its selector names that weapon rather than
      # every attack the character has. An armour rune's bonus is to its wearer's skill, and it is counted
      # only from the suit they wear, so naming the skill is right for it.
      it "should name the weapon it is etched on rather than a statistic" do
        Global.read_config('pf2e_runes').each_pair do |name, info|
          next if info['kind'] == 'armor'

          Array(info['rules']).each do |row|
            expect(row['selector']).to match(/\A\{item\|id\}-/), "#{name}: #{row['selector']}"
          end
        end
      end

      it "should say what kind of thing each rune goes on" do
        kinds = Global.read_config('pf2e_runes').values.map { |info| info['kind'] }.uniq

        expect(kinds.sort).to eq %w{armor weapon}
      end

      # Every rule a rune carries goes through the same reader as a feat's, so every field has to be one
      # that reader knows.
      it "should carry only fields the rules reader reads" do
        strays = Global.read_config('pf2e_runes').flat_map { |name, info|
          Array(info['rules']).flat_map { |row|
            kind = Pf2e::Rules::BY_KEY[row['key'].to_s]

            (row.keys.map(&:to_s) - (kind ? kind['fields'] : [])).map { |field| "#{name}: #{field}" }
          }
        }

        expect(strays).to eq []
      end
    end

    # Foundry automates no armour rune, so these are written by hand in the importer from the runes' text.
    describe "armour runes" do
      before(:each) do
        @skills = %w{Stealth Acrobatics}.map { |name| Pf2eSkills.create_skill_for_char(name, @char) }
      end

      after(:each) { @skills.each(&:delete) }

      def armor(runes, equipped: true)
        info = Global.read_config('pf2e_armor', 'Leather Armor') || raise('no Leather Armor')
        item = Pf2egear.create_item(@char, 'armor', 'Leather Armor', 1, info)
        item.update(:equipped => equipped,
                    :runes => { 'fundamental' => { 'potency' => 1 }, 'property' => { 'list' => runes } })
        @items << item

        item
      end

      def bonus(skill, options = [])
        Pf2eSkills.get_skill_bonus(reread, skill, options)
      end

      it "should give a greater shadow rune's +2 to Stealth while the armour is worn" do
        plain = bonus('Stealth')

        armor([ 'Greater Shadow' ])

        expect(bonus('Stealth')).to eq plain + 2
      end

      it "should name the rune in the breakdown, as an item bonus" do
        armor([ 'Greater Shadow' ])

        row = Pf2eSkills.skill_breakdown(reread, 'Stealth')['modifiers'].find { |one| one['source'] == 'Greater Shadow' }

        expect(row).to include('type' => 'item', 'value' => 2, 'enabled' => true)
      end

      it "should give nothing from a suit that is carried but not worn" do
        plain = bonus('Stealth')

        armor([ 'Greater Shadow' ], :equipped => false)

        expect(bonus('Stealth')).to eq plain
      end

      it "should give a slick rune's bonus to Escape and Squeeze, and to no other Acrobatics check" do
        plain = bonus('Acrobatics')

        armor([ 'Slick' ])

        expect(bonus('Acrobatics')).to eq plain
        expect(bonus('Acrobatics', [ 'action:escape' ])).to eq plain + 1
        expect(bonus('Acrobatics', [ 'action:squeeze' ])).to eq plain + 1
        expect(bonus('Acrobatics', [ 'action:balance' ])).to eq plain
      end
    end

    # Handwraps of mighty blows are not attacked with. Invested, their runes are every unarmed attack's.
    describe "handwraps of mighty blows" do
      before(:each) do
        @combat.update(:weapon_prof => { 'unarmed' => 'trained' },
                       :unarmed_attacks => { 'Fist' => { 'damage' => '1d4', 'damage_type' => 'B', 'group' => 'Brawling',
                                                         'traits' => %w(agile finesse nonlethal unarmed) } })
      end

      def handwraps(invested: true, runes: [])
        item = weapon('Handwraps of Mighty Blows (+1 Striking)', :runes => runes)
        item.update(:invested => invested,
                    :runes => { 'fundamental' => { 'potency' => 1, 'power' => 1 }, 'property' => { 'list' => runes } })
        item
      end

      def fist
        Pf2eCombat.unarmed_descriptor('Fist', reread.combat.unarmed_attacks['Fist'], 'trained', reread)
      end

      it "should give an unarmed attack their potency and striking runes once invested" do
        before = Pf2e::Stat.total(reread, 'attack', fist)
        handwraps

        expect(Pf2e::Stat.total(reread, 'attack', fist)).to eq before + 1
        expect(Pf2e::Damage.formula(reread, fist)).to start_with '2d4'
      end

      it "should give nothing while they are not invested" do
        handwraps(:invested => false)

        expect(fist['rune']).to eq 0
        expect(Pf2e::Damage.formula(reread, fist)).to start_with '1d4'
      end

      # A property rune's rules name the item it is etched on, which for handwraps is not the fist.
      it "should give an unarmed attack their property runes" do
        handwraps(:runes => [ 'Flaming' ])

        expect(Pf2e::Damage.formula(reread, fist)).to include '1d6 fire'
      end

      # The inventory says whether an item is invested in every category, and `-` for one with nothing to
      # invest. The row is read up to its rune line, which follows it.
      it "should say in the inventory whether they are invested" do
        wraps = handwraps(:invested => false)
        listing = Pf2egear::Pf2eDisplayGearTemplate.new(reread, double(:screen_reader => false))
        row = ->(item, i) { listing.format_wp(reread, item, i).split('%r').first }

        expect(row.(wraps, 0)).to match(/No\s*\z/)

        wraps.update(:invested => true)

        expect(row.(PF2Weapon[wraps.id], 0)).to match(/Yes\s*\z/)
        expect(row.(weapon, 1)).to match(/-\s*\z/)
      end

      it "should list their runes under them in the inventory" do
        wraps = handwraps(:runes => [ 'Flaming' ])
        listing = Pf2egear::Pf2eDisplayGearTemplate.new(reread, double(:screen_reader => false))

        expect(listing.format_wp(reread, wraps, 0)).to end_with "Runes:%xn #{Pf2egear.rune_summary(wraps, 'weapons')}"
        expect(Pf2egear.rune_summary(wraps, 'weapons')).to end_with 'Flaming'
      end

      it "should not offer them as a Strike of their own" do
        handwraps

        names = Pf2e::Actors.of(reread).attacks.map { |names, _attack| names.first }

        expect(names).to include 'Fist'
        expect(names.grep(/Handwraps/)).to eq []
      end

      def typed(klass, text)
        cmd = klass.new(double.as_null_object, Command.new(text), reread)
        cmd.parse_args
        cmd.handle
      end

      # Their catalogue writes the trait `Invested`, the magic item catalogue `invested`. Investing takes
      # effect at once, and the day's preparations invest it again.
      it "should be invested at once by invest, and every day after" do
        item = handwraps(:invested => false)

        typed(Pf2egear::PF2InvestCmd, 'invest weapons/0')

        expect(PF2Weapon[item.id].invested).to be true
        expect(PF2Weapon[item.id].invest_on_refresh).to be true
        expect(Pf2e::Damage.formula(reread, fist)).to start_with '2d4'
      end

      it "should finish investing an item already set for the day" do
        item = handwraps(:invested => false)
        item.update(:invest_on_refresh => true)

        typed(Pf2egear::PF2InvestCmd, 'invest weapons/0')

        expect(PF2Weapon[item.id].invested).to be true
      end

      it "should stop at once on uninvest" do
        item = handwraps
        item.update(:invest_on_refresh => true)

        typed(Pf2egear::PF2UninvestCmd, 'uninvest weapons/0')

        expect(PF2Weapon[item.id].invested).to be false
        expect(PF2Weapon[item.id].invest_on_refresh).to be false
      end
    end

    describe "a rune that adds damage" do
      it "should add its die to the weapon it is on" do
        plain = damage(weapon)['formula']
        flaming = damage(weapon(runes: [ 'Flaming' ]))['formula']

        expect(plain).to_not include 'fire'
        expect(flaming).to include '1d6 fire'
      end

      it "should not add it to another weapon" do
        weapon('Longsword', :runes => [ 'Flaming' ])
        dagger = weapon('Dagger')

        expect(damage(dagger)['formula']).to_not include 'fire'
      end

      # A flaming rune's persistent d10 is for a critical hit only, which the damage reader already knows
      # how to place - it is the same `critical` a feat's extra die uses.
      it "should keep a critical-only die out of the ordinary roll" do
        sword = weapon(:runes => [ 'Flaming' ])

        expect(damage(sword)['formula']).to_not include 'd10'
        expect(damage(sword)['critical']).to include 'd10'
      end

      # Brilliant's spirit die is for a fiend, which is a circumstance about the target and off until the
      # player says otherwise.
      it "should hold a die back until the circumstance it names holds" do
        sword = weapon(:runes => [ 'Brilliant' ])

        expect(damage(sword)['formula']).to_not include 'spirit'
        expect(damage(sword, [ 'target:trait:fiend' ])['formula']).to include 'spirit'
      end

      it "should report the one it held back rather than hiding it" do
        sword = weapon(:runes => [ 'Brilliant' ])

        expect(damage(sword)['conditional'].map { |row| row['source'] }).to include 'Brilliant'
      end
    end

    # Shockwave's splash is worth the weapon's own number of damage dice, which is a formula reading the
    # weapon it is etched on.
    describe "a rune worth what the weapon rolls" do
      # The splash is worth `@item.baseDamage.dice`, which is the weapon's own dice before anything adds
      # to them - a staff rolls one, so the splash is one.
      it "should read the weapon's own dice" do
        staff = weapon('Bo Staff', :runes => [ 'Shockwave' ])

        expect(damage(staff)['formula']).to include '1 splash bludgeoning'
      end

      # And only where the rune says: shockwave is for a melee weapon dealing bludgeoning damage.
      it "should do nothing to a weapon the rune is not about" do
        sword = weapon('Longsword', :runes => [ 'Shockwave' ])

        expect(damage(sword)['formula']).to_not include 'bludgeoning'
      end
    end

    describe "a rune that changes the outcome" do
      # Keen: a natural 19 with a slashing or piercing weapon is a critical hit.
      def check
        Pf2e::Check.of(reread, 'attack', Pf2eCombat.attack_descriptor(reread, @sword))
      end

      before(:each) { @sword = weapon(:runes => [ 'Keen' ], :potency => 1) }

      it "should turn a near miss into a critical hit" do
        held = check

        expect(held.outcome(held.total + 1, held.total, 19)).to eq Pf2e::Degree::CRITICAL_SUCCESS
      end

      it "should leave a roll that was not a nineteen alone" do
        held = check

        expect(held.outcome(held.total + 1, held.total, 15)).to eq Pf2e::Degree::SUCCESS
      end

      it "should do nothing for a weapon it is not etched on" do
        @sword = weapon('Longsword')
        held = check

        expect(held.outcome(held.total + 1, held.total, 19)).to eq Pf2e::Degree::SUCCESS
      end
    end
  end
end
