require "plugin_test_loader"

module AresMUSH

  # The assistive items catalogue, as `scripts/import_foundry_assistive.py` writes it.
  describe "the assistive items catalogue" do

    def catalogue
      YAML.load_file('game/config/pf2e_assistiveitems.yml')['pf2e_assistiveitems']
    end

    it "should give every item the fields the other gear tables have" do
      missing = catalogue.reject do |_name, row|
        row['shortdesc'].to_s.strip != '' && row['bulk'] && row['level'] && row['price'].to_i.positive? && row['traits'].is_a?(Array)
      end

      expect(missing.keys).to eq []
    end

    # Foundry keeps Chair Storage as a container, so it's a bag here: the first 2 Bulk in it don't count.
    it "should sell chair storage only as a bag" do
      bags = YAML.load_file('game/config/pf2e_bags.yml')['pf2e_bags']

      expect(catalogue.keys).to_not include 'Chair Storage'
      expect(bags['Chair Storage']['bulk_bonus']).to eq 2
    end

    it "should be in no other item table" do
      others = %w{pf2e_gear pf2e_magicitem pf2e_bags pf2e_consumables}.flat_map do |table|
        YAML.load_file("game/config/#{table}.yml")[table].keys
      end

      expect(catalogue.keys & others).to eq []
    end
  end

  # A cane, a prosthesis, a wheelchair: bought like gear, but each its own row, and working only while it's
  # equipped.
  describe "assistive items", :dbtest => true do

    before(:each) do
      bootstrapper = AresMUSH::Bootstrapper.new
      bootstrapper.config_reader.load_game_config
      bootstrapper.db.load_config

      @char = Character.create(:name => "Assist#{rand(1000000)}", :pf2_level => 1, :pf2_conditions => {}, :pf2_traits => [],
                               :pf2_derived => {}, :pf2_feats => {}, :pf2_apex => {})
      @combat = Pf2eCombat.create(:character => @char)
      @char.update(:combat => @combat)
      @abilities = Pf2e::ABILITIES.map { |name| Pf2eAbilities.create(:character => @char, :name => name, :base_val => 12) }
      @said = []
      @client = double('client', :screen_reader => false)
      allow(@client).to receive(:emit_success) { |message| @said << message }
      allow(@client).to receive(:emit_failure) { |message| @said << message }
      allow(@client).to receive(:emit_ooc) { |message| @said << message }
    end

    after(:each) do
      PF2AssistiveItem.find(:character_id => @char.id).each(&:delete)
      PF2Bag.find(:character_id => @char.id).each(&:delete)
      (@abilities + [ @combat, @char ]).each(&:delete)
    end

    def reread
      Character[@char.id]
    end

    def give(name)
      Pf2egear.create_item(@char, 'assistive', name, 1, Global.read_config('pf2e_assistiveitems', name))
    end

    def run(klass, text)
      cmd = klass.new(@client, Command.new(text), reread)
      cmd.parse_args
      cmd.handle
    end

    def mask
      reread.assistive_items.to_a.first
    end

    def disease_save
      Pf2e::Stat.of(reread, 'save', 'fortitude', [ 'disease' ])['total']
    end

    it "should give each item a row of its own, with the catalogue's Bulk and price" do
      give('Cane')
      give('Cane')

      canes = reread.assistive_items.to_a

      expect(canes.size).to eq 2
      expect(canes.first.bulk).to eq 0.1
      expect(canes.first.price).to eq 50
    end

    it "should equip and unequip under either spelling of the category" do
      give('Prosthesis')

      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=0')
      expect(mask.equipped).to be true

      run(Pf2egear::PF2GearUnequipCmd, 'gear/unequip assistiveitems=0')
      expect(mask.equipped).to be false
    end

    it "should count a face mask's bonus against disease only while it's equipped" do
      give('Basic Face Mask')
      plain = disease_save

      expect(disease_save).to eq plain

      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=0')

      expect(disease_save).to eq plain + 1
      expect(Pf2e::Stat.of(reread, 'save', 'fortitude')['total']).to eq plain
    end

    it "should not let the owner equip an item their animal companion wears" do
      give('Guide Harness')
      mask.update(:companion => 'companion-1')

      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=0')

      expect(mask.equipped).to be false
      expect(@said.last).to include 'Guide Harness'
    end

    it "should take an item off its owner as it goes on their animal companion" do
      give('Basic Companion Chair')
      mask.update(:equipped => true)

      Pf2e::Companion::Gear.put_on!(mask, { 'id' => 'companion-1' }, :invest => false)

      expect(mask.equipped).to be false
      expect(mask.companion).to eq 'companion-1'
    end

    it "should keep an equipped item out of a bag" do
      give('Crutch')
      bag = Pf2egear.create_item(@char, 'bags', 'Chair Storage', 1, Global.read_config('pf2e_bags', 'Chair Storage'))
      mask.update(:equipped => true)

      expect(Pf2egear::Stowing.store(bag, 'assistive', mask).code).to eq :worn

      mask.update(:equipped => false)
      Pf2egear::Stowing.store(bag, 'assistive', mask)

      expect(bag.assistive.to_a.map(&:name)).to eq [ 'Crutch' ]
    end

    def carried
      Pf2egear::Bulk.total(reread)
    end

    # Player Core: the wheelchair's own Bulk doesn't count while riding in it.
    it "should not count a wheelchair's own Bulk while it's equipped" do
      give('Wheelchair')

      expect(carried).to eq 20

      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=0')

      expect(carried).to eq 0
    end

    it "should still count what's stowed in its chair storage, past the 2 Bulk it takes" do
      give('Wheelchair')
      give("Traveling Companion's Chair")
      give('Guide Harness')
      give('Basic Companion Chair')
      storage = Pf2egear.create_item(@char, 'bags', 'Chair Storage', 1, Global.read_config('pf2e_bags', 'Chair Storage'))
      chair, stowed = reread.assistive_items.to_a.partition { |one| one.name == 'Wheelchair' }.then { |found, rest| [ found.first, rest ] }
      stowed.each { |one| Pf2egear::Stowing.store(storage, 'assistive', one) }
      chair.update(:equipped => true)

      expect(carried).to eq 10
    end

    it "should ride one wheelchair at a time" do
      give('Wheelchair')
      give("Traveler's Chair")

      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=0')
      run(Pf2egear::PF2GearEquipCmd, 'gear/equip assistive=1')

      riding = reread.assistive_items.to_a.select(&:equipped)

      expect(riding.size).to eq 1
      expect(@said.last).to include riding.first.name
    end

    it "should list them under their own heading in gear, and on the profile" do
      give('Wheelchair')
      mask.update(:equipped => true)

      rows = Pf2egear::Pf2eDisplayGearTemplate.new(reread, @client).assistive_items

      expect(rows.size).to eq 1
      expect(rows.first).to include('Wheelchair', 'Yes')
      expect(Pf2egear::InventoryView.of(reread)[:assistive])
        .to eq [ { item: { name: 'Wheelchair', kind: 'item' }, bulk: '2', equipped: true } ]
    end
  end

  # Magical assistive items come only through the Magical Assistive Items RPP spend: staff unlock one purchase
  # with `admin/access <character>/item=<item>`, and the vendor never buys one back.
  describe "magical assistive items", :dbtest => true do

    before(:each) do
      bootstrapper = AresMUSH::Bootstrapper.new
      bootstrapper.config_reader.load_game_config
      bootstrapper.db.load_config

      @char = Character.create(:name => "Spend#{rand(1000000)}", :pf2_level => 5, :pf2_money => 1_000_000, :pf2_conditions => {},
                               :pf2_traits => [], :pf2_derived => {}, :pf2_feats => {}, :pf2_features => {}, :pf2_apex => {},
                               :pf2_base_info => { 'charclass' => 'Fighter' })
      @combat = Pf2eCombat.create(:character => @char)
      @char.update(:combat => @combat)
      @abilities = Pf2e::ABILITIES.map { |name| Pf2eAbilities.create(:character => @char, :name => name, :base_val => 12) }
      allow_any_instance_of(Character).to receive(:is_approved?).and_return(true)
      allow_any_instance_of(Character).to receive(:has_permission?).and_return(true)
      allow(Login).to receive(:notify)
      allow(Login).to receive(:find_game_client).and_return(nil)

      @said = []
      @client = double('client', :screen_reader => false, :logged_in? => true)
      %i{emit emit_success emit_failure emit_ooc}.each do |kind|
        allow(@client).to receive(kind) { |message| @said << message }
      end
    end

    after(:each) do
      PF2AssistiveItem.find(:character_id => @char.id).each(&:delete)
      PF2Weapon.find(:character_id => @char.id).each(&:delete)
      @char.grants.each(&:delete)
      @char.sheet_caches.each(&:delete)
      (@abilities + [ @combat, @char ]).each(&:delete)
    end

    def reread
      Character[@char.id]
    end

    def give(text)
      Pf2egear::PF2ItemGiveCmd.new(@client, Command.new("item/give #{text}"), reread).on_command
    end

    def buy(text)
      Pf2egear::PF2BuyCmd.new(@client, Command.new("buy #{text}"), reread).on_command
    end

    def sell(text)
      Pf2egear::PF2SellCmd.new(@client, Command.new("sell #{text}"), reread).on_command
    end

    def browse(text)
      Pf2egear::PF2BrowseGearCmd.new(@client, Command.new("browse #{text}"), reread).on_command
    end

    def eyes
      reread.assistive_items.to_a.map(&:name)
    end

    it "should mark every magical item in the catalogue, and none of the mundane ones" do
      items = YAML.load_file('game/config/pf2e_assistiveitems.yml')['pf2e_assistiveitems']
      gated = items.select { |_name, info| info['assistive_spend'] }.keys

      expect(gated).to include('Spyglass Eye', 'Magical Hearing Aid', 'Wand Cane')
      expect(gated).to_not include('Cane', 'Wheelchair')
      expect(Global.read_config('pf2e_weapons', 'Batsbreath Cane', 'assistive_spend')).to be true
    end

    it "should never sell one, and say how to get one" do
      buy('assistive = Spyglass Eye')

      expect(eyes).to eq []
      expect(reread.pf2_money).to eq 1_000_000
      expect(@said.last).to include 'Magical Assistive Items RPP spend'
    end

    it "should never sell the batsbreath cane, even at its level" do
      reread.update(:pf2_level => 10)
      buy('weapons = Batsbreath Cane')

      expect(reread.weapons.to_a).to eq []
      expect(@said.last).to include 'Magical Assistive Items RPP spend'
    end

    it "should leave them out of browse, and keep the mundane ones" do
      browse('assistive')
      listed = @said.join("\n")

      expect(listed).to include 'Cane'
      expect(listed).to_not include 'Spyglass Eye'
      expect(listed).to_not include 'Wand Cane'
    end

    it "should let staff give one, at its price" do
      give("#{@char.name}=assistive/Spyglass Eye")

      expect(eyes).to eq [ 'Spyglass Eye' ]
      expect(reread.pf2_money).to eq 1_000_000 - 16000
    end

    it "should let staff give the batsbreath cane as a weapon, with its runes" do
      give("#{@char.name}=weapons/Batsbreath Cane")
      expect(reread.weapons.to_a).to eq []

      reread.update(:pf2_level => 10)
      give("#{@char.name}=weapons/Batsbreath Cane")

      cane = reread.weapons.to_a.first
      expect(cane.name).to eq 'Batsbreath Cane'
      expect(Pf2egear.property_list(cane)).to eq [ 'Thundering' ]
    end

    it "should never buy one back" do
      give("#{@char.name}=assistive/Magical Prosthetic Eye")

      sell('assistive = 0')

      expect(eyes).to eq [ 'Magical Prosthetic Eye' ]
      expect(@said.last).to include "vendor won't buy it"
    end

    # Assistive items have no formulas at all, mundane or magical, under either spelling of the category.
    it "should sell no formula for an assistive item" do
      [ 'assistive=Spyglass Eye', 'assistiveitems=Cane' ].each do |args|
        Pf2e::PF2FormulaBuyCmd.new(@client, Command.new("formula/buy #{args}"), reread).on_command

        expect(@said.last).to eq t('pf2e.formula_no_assistive')
      end

      expect(Pf2e::Crafting.known_or_picked(reread).to_s).to_not include 'Cane'
    end

    it "should offer no assistive item in a formula pick" do
      expect(Pf2e::Crafting.pool_categories('category' => [ 'assistive' ])).to eq []
      expect(Pf2e::Crafting.pool_categories('category' => [ 'weapons', 'assistiveitems' ])).to eq [ 'weapons' ]
    end

    # The Batsbreath Cane is a weapon, so it's kept out of formulas by its own mark, whoever asks.
    it "should have no formula for the batsbreath cane, bought or given by staff" do
      reread.update(:pf2_level => 10)
      Pf2e::PF2FormulaBuyCmd.new(@client, Command.new('formula/buy weapons=Batsbreath Cane'), reread).on_command

      expect(@said.last).to eq t('pf2e.formula_no_assistive')
      expect(Pf2e::Crafting.entry('weapons', 'Batsbreath Cane').code).to eq :no_formula
      expect(Pf2e::Crafting.known_or_picked(reread).to_s).to_not include 'Batsbreath'
    end

    it "should still find a weapon's formula that isn't gated" do
      expect(Pf2e::Crafting.entry('weapons', 'Bastard Sword').ok?).to be true
    end
  end
end
