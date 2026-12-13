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
end
