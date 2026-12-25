require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The Pathfinder Compendium's cards and index, built from config. Each builder only reads fields and
    # formats them, so these specs run on a small hand-written config.
    describe Lookup do

      LOOKUP_CONFIG = {
        'pf2e' => { 'lookup_anonymous' => true },
        'pf2e_spells' => {
          'Fireball' => {
            'base_level' => 3, 'traits' => [ 'concentrate', 'fire', 'manipulate' ], 'tradition' => [ 'arcane', 'primal' ],
            'actions' => 2, 'area' => '20-foot burst', 'range' => '500 feet',
            'effect' => 'A roaring blast of fire detonates at a spot you designate, dealing 6d6 fire damage.',
            'heighten' => '**+1:** The damage increases by 2d6.'
          },
          'Dragon Wings' => {
            'base_level' => 4, 'traits' => [ 'uncommon', 'concentrate' ], 'tradition' => [ 'arcane' ], 'actions' => 2,
            'duration' => '10 minutes', 'effect' => 'You grow wings. Then cast *fireball* if you like.',
            'heighten' => '**5th:** Your fly Speed increases.%r**6th:** You also gain resistance.'
          },
          'Shield' => {
            'base_level' => 'cantrip', 'traits' => [ 'cantrip', 'force' ], 'tradition' => [ 'arcane' ], 'actions' => 1,
            'effect' => 'A shield of force.'
          },
          'Lay on Hands' => {
            'base_level' => 1, 'traits' => [ 'focus', 'champion' ], 'actions' => 1, 'effect' => 'You heal.'
          },
          'Force Barrage' => { 'base_level' => 1, 'traits' => [], 'tradition' => [ 'arcane' ], 'actions' => '1 to 3', 'effect' => 'Darts.' },
          'Know the Way' => { 'base_level' => 'cantrip', 'traits' => [ 'cantrip' ], 'actions' => 1, 'effect' => 'Directions.' },
          'Augury' => { 'base_level' => 2, 'traits' => [ 'prediction' ], 'tradition' => [ 'divine' ], 'actions' => '10 minutes', 'effect' => 'A glimpse.' },
          'Soothe' => { 'base_level' => 1, 'traits' => [], 'tradition' => [ 'occult' ], 'actions' => '1 or 2', 'effect' => 'Calm.' }
        },
        'pf2e_feats' => {
          'Shield Block' => {
            'feat_type' => [ 'General' ], 'traits' => [ 'general' ], 'prereq' => { 'level' => 1 },
            'shortdesc' => '**Trigger** While you have your shield raised, you would take damage.%r%rYou snap your shield in place.'
          },
          'Reactive Shield' => {
            'feat_type' => [ 'Charclass' ], 'traits' => [ 'fighter' ], 'assoc_charclass' => [ 'Fighter' ],
            'prereq' => { 'level' => 4, 'feat' => [ 'Shield Block' ], 'skill' => 'Athletics/expert' },
            'shortdesc' => '**Frequency** once per day; **Requirements** You are wielding a shield.%r%rYou raise it.'
          },
          'Battle Medicine' => {
            'feat_type' => [ 'Skill', 'General' ], 'traits' => [ 'Healing', 'Manipulate' ], 'assoc_skill' => 'Medicine',
            'prereq' => { 'level' => 1, 'skill' => 'Medicine/trained' }, 'shortdesc' => 'You patch up wounds.'
          },
          'Hidden Network' => {
            'feat_type' => [ 'Skill' ], 'traits' => [ 'skill' ], 'uncommon' => true, 'actions' => 'free',
            'prereq' => { 'level' => 2 }, 'shortdesc' => 'You know people.'
          }
        },
        'pf2e_actions' => {
          'Aid' => {
            'from' => 'action', 'type' => 'reaction', 'traits' => [], 'category' => 'interaction',
            'description' => 'Trigger An ally is about to act.%rRequirements You have prepared to help.%rYou help.' \
                             '%rCritical Success You grant a +2 circumstance bonus.%rSuccess You grant a +1 bonus.%rEffect: Aid'
          },
          'Demoralize' => {
            'from' => 'action', 'type' => 'action', 'cost' => 1, 'traits' => [ 'auditory', 'mental' ], 'category' => 'interaction',
            'frequency' => { 'max' => 1, 'per' => 'PT10M' }, 'description' => 'You shout.%rCritical Failure Nothing.'
          },
          'Drive' => { 'from' => 'action', 'type' => 'action', 'cost' => '1 to 3', 'traits' => [ 'move' ], 'category' => 'interaction',
                       'description' => 'You pilot your vehicle.' },
          'Quick Tincture' => { 'from' => 'action', 'type' => 'action', 'cost' => 1, 'traits' => [], 'category' => 'interaction',
                                'description' => 'Cost 1 versatile vial%rRequirements You have a free hand.%rYou brew.' },
          'Battle Medicine' => { 'from' => 'feat', 'type' => 'action', 'cost' => 1, 'traits' => [] },
          'Shield Block' => { 'from' => 'feat', 'type' => 'reaction', 'traits' => [] }
        },
        'pf2e_weapons' => {
          'Adze' => {
            'wp_type' => 'melee', 'category' => 'martial', 'traits' => [ 'Forceful', 'Sweep' ], 'level' => 0, 'price' => 100,
            'wp_damage' => 'd10', 'wp_damage_type' => 'S', 'hands' => 2, 'range' => 0, 'reload' => 0, 'bulk' => 2, 'group' => 'Axe'
          },
          'Animal Staff' => {
            'wp_type' => 'melee', 'category' => 'simple', 'traits' => [ 'Magical', 'Staff', 'Two-Handed' ], 'level' => 4,
            'price' => 9000, 'wp_damage' => 'd4', 'wp_damage_2h' => 'd8', 'wp_damage_type' => 'B', 'hands' => 1, 'range' => 0,
            'reload' => 0, 'bulk' => 1, 'group' => 'Club',
            'staff' => { 'of' => 'Animal Staff', 'spells' => { 'cantrip' => [ 'Know the Way' ], 1 => [ 'Force Barrage' ] } }
          },
          'Bloodletting Kukri' => {
            'wp_type' => 'melee', 'category' => 'martial', 'traits' => [ 'Agile', 'Uncommon' ], 'level' => 6, 'price' => 24000,
            'wp_damage' => 'd6', 'wp_damage_type' => 'S', 'hands' => 1, 'range' => 0, 'reload' => 0, 'bulk' => 0.1,
            'group' => 'Knife', 'runes' => { 'fundamental' => { 'potency' => 1, 'power' => 1 } }
          }
        },
        'pf2e_armor' => {
          'Breastplate' => {
            'category' => 'medium', 'traits' => [], 'level' => 0, 'price' => 800, 'ac_bonus' => 4, 'dex_cap' => 1,
            'check_penalty' => -2, 'speed_penalty' => -5, 'min_str' => 16, 'bulk' => 2, 'group' => 'Plate'
          },
          'Dragonplate (Avarice)' => { 'category' => 'heavy', 'traits' => [ 'uncommon', 'magical' ], 'level' => 16, 'price' => 1000000,
                                       'ac_bonus' => 6, 'dex_cap' => 0, 'bulk' => 4, 'group' => 'Plate', 'shortdesc' => 'Scales.' },
          'Dragonplate (Brine)' => { 'category' => 'heavy', 'traits' => [ 'uncommon', 'magical' ], 'level' => 16, 'price' => 1000000,
                                     'ac_bonus' => 6, 'dex_cap' => 0, 'bulk' => 4, 'group' => 'Plate', 'shortdesc' => 'Scales.' }
        },
        'pf2e_dragons' => {
          'replaces' => {
            'Conspirator' => { 'name' => 'Avarice', 'tradition' => 'occult', 'damage' => 'poison', 'save' => 'Fortitude', 'breath' => 'cone' },
            'Brine' => { 'name' => 'Brine', 'tradition' => 'primal', 'damage' => 'bludgeoning', 'save' => 'Reflex', 'breath' => 'line' }
          }
        },
        'pf2e_shields' => {
          'Buckler' => { 'ac_bonus' => 1, 'bulk' => 0.1, 'hardness' => 3, 'hp' => 6, 'level' => 0, 'price' => 100, 'speed_penalty' => 0, 'traits' => [] }
        },
        'pf2e_runes' => {
          'Quickstrike' => { 'kind' => 'weapon', 'usage' => 'melee-weapon', 'level' => 16, 'price' => 1000000, 'rarity' => 'rare', 'traits' => [ 'magical' ] }
        },
        'pf2e_consumables' => {
          "Alchemist's Fire (Lesser)" => {
            'bulk' => 0.1, 'level' => 1, 'price' => 300, 'traits' => [ 'alchemical', 'bomb', 'consumable' ],
            'bomb' => { 'dice' => 1, 'die' => 'd8', 'damage_type' => 'fire', 'persistent' => 1, 'persistent_type' => 'fire', 'splash' => 1, 'range' => 20 }
          },
          'Giant Centipede Venom' => {
            'activate' => 2, 'bulk' => 0.1, 'level' => 1, 'price' => 400, 'traits' => [ 'poison' ],
            'affliction' => 'Saving Throw DC 17 Fortitude%rStage 1 1d4 poison damage (1 round)'
          },
          'Beacon Shot' => { 'bulk' => 0, 'level' => 3, 'price' => 1000, 'traits' => [ 'consumable', 'magical' ], 'ammo' => true },
          'Silver Ammunition (Low-Grade)' => { 'bulk' => 0, 'level' => 2, 'price' => 400, 'traits' => [ 'consumable' ],
                                               'ammunition' => { 'material' => 'silver' } }
        },
        'pf2e_gear' => {
          'Chalk' => { 'bulk' => 0, 'level' => 0, 'price' => 1, 'traits' => [] }
        },
        'pf2e_bags' => {
          'Backpack' => { 'price' => 10, 'level' => 0, 'bulk' => 0, 'bulk_bonus' => 2, 'capacity' => 4 }
        },
        'pf2e_magicitem' => {
          'Beacon Shot' => { 'traits' => [ 'magical' ], 'level' => 9, 'price' => 1, 'bulk' => 1,
                             'shortdesc' => '**Activate** A (manipulate)%r%rThe shaft sparks.' },
          'Skeleton Key' => { 'traits' => [ 'magical' ], 'level' => 5, 'price' => 12500, 'bulk' => 0, 'usage' => 'held' },
          'Coyote Cloak' => { 'traits' => [ 'invested', 'magical' ], 'level' => 3, 'price' => 6000, 'bulk' => 0.1, 'usage' => 'worn' },
          'Wand of Shardstorm (1st-Rank Spell)' => {
            'traits' => [ 'magical', 'wand' ], 'level' => 5, 'price' => 16000, 'bulk' => 0.1, 'spell' => 'Force Barrage',
            'spell_rank' => 1, 'shortdesc' => 'You cast *force barrage* at 1st rank.'
          }
        },
        'pf2e_fundamental_runes' => {
          'weapon' => {
            'potency' => { 1 => { 'name' => '+1 Weapon Potency', 'level' => 2, 'price' => 3500, 'rarity' => 'common' } },
            'striking' => { 1 => { 'name' => 'Striking', 'level' => 4, 'price' => 6500, 'rarity' => 'common' } }
          }
        },
        'pf2e_spell_items' => {
          'wand' => {
            'category' => 'magicitem', 'name' => 'Wand of %{spell} (rank %{rank})', 'bulk' => 0.1, 'traits' => [ 'magical', 'wand' ],
            'max_rank' => 9, 'ranks' => { 1 => { 'level' => 3, 'price' => 6000 }, 3 => { 'level' => 7, 'price' => 36000 } }
          }
        },
        'pf2e_renames' => {
          'spells' => { 'Magic Missile' => { 'status' => 'renamed', 'to' => 'Force Barrage' },
                        'Gone Spell' => { 'status' => 'removed' } },
          'feats' => {}
        },
        'pf2e_conditions' => {
          'Frightened' => {
            'short_descr' => "You're gripped by fear.", 'value' => true, 'override' => false,
            'description' => "You're gripped by fear. You take a status penalty equal to this value.%r%rIt decreases by 1."
          },
          'Prone' => { 'short_descr' => "You're lying on the ground.", 'value' => false, 'override' => false,
                       'description' => "You're lying on the ground. You are off-guard." },
          'Controlled' => { 'short_descr' => 'You are no longer in control of your own actions.', 'value' => false }
        },
        'pf2e_animal_companions' => {
          'types' => {
            'Scorpion' => {
              'rarity' => 'common', 'traits' => [ 'animal' ], 'size' => 'Small', 'hp' => 6, 'skill' => 'Stealth',
              'attributes' => { 'Strength' => 3, 'Dexterity' => 1, 'Constitution' => 2, 'Intelligence' => -4, 'Wisdom' => 1, 'Charisma' => 0 },
              'senses' => [ 'darkvision' ], 'speeds' => { 'land' => 40, 'climb' => 20 },
              'attacks' => [ { 'name' => 'Stinger', 'die' => 'd6', 'damage_type' => 'piercing',
                               'extra' => { 'dice' => 1, 'die' => 'd4', 'damage_type' => 'poison' } },
                             { 'name' => 'Pincer', 'die' => 'd6', 'damage_type' => 'slashing', 'traits' => [ 'agile' ] } ],
              'special' => 'The stinger deals poison.', 'support' => 'Your foe takes **poison**.',
              'maneuver' => { 'name' => 'Grab and Sting', 'actions' => 2, 'traits' => [ 'attack' ],
                              'description' => '**Requirements** It is adjacent.%rIt grabs, then stings.' }
            },
            'Horse' => {
              'rarity' => 'common', 'traits' => [ 'animal' ], 'size' => 'Medium', 'sizes' => [ 'Medium', 'Large' ], 'hp' => 8,
              'skill' => 'Survival', 'attributes' => {}, 'speeds' => { 'land' => 40 }, 'mount' => true,
              'attacks' => [ { 'name' => 'Hoof', 'die' => 'd6', 'damage_type' => 'bludgeoning' } ],
              'support' => 'The foe becomes frightened 1.', 'maneuver' => { 'name' => 'Gallop', 'actions' => 2, 'frequency' => 'once per hour',
                                                                             'description' => 'It runs, then Demoralizes.' }
            },
            'Riding Drake' => { 'rarity' => 'uncommon', 'traits' => [ 'dragon' ], 'size' => 'Large' }
          },
          'stages' => { 'mature' => { 'grow' => true, 'description' => 'It grows.%r- It gets stronger.' } },
          'specializations' => {
            'Auspice' => { 'only_for' => [ 'Auspicious Mount' ], 'description' => 'It looks like a servitor.' },
            'Racer' => { 'description' => 'It races.' }
          }
        }
      }.freeze

      before(:each) do
        allow(Global).to receive(:read_config) do |section, key = nil|
          table = LOOKUP_CONFIG[section]
          key.nil? ? table : (table || {})[key]
        end
        allow(Lookup).to receive(:t) { |key, args = {}| "#{key} #{args.values.join('/')}" }

        Lookup.clear!
      end

      after(:each) { Lookup.clear! }

      def card(key)
        Lookup.card_for_key(key)
      end

      def stat(found, label)
        (found[:stats].find { |one| one.first == label } || []).last
      end

      describe "a spell" do
        it "should show its rank, actions, traits, stats and heightened entry" do
          found = card('spell:fireball')

          expect(found[:name]).to eq 'Fireball'
          expect(found[:label]).to eq 'Spell 3'
          expect(found[:actions]).to include '2action-w.webp'
          expect(found[:traits]).to eq [ 'Concentrate', 'Fire', 'Manipulate' ]
          expect(found[:stats].map(&:first)).to eq [ 'Traditions', 'Range', 'Area' ]
          expect(stat(found, 'Traditions')).to eq 'arcane, primal'
          expect(found[:after]).to eq '<p><strong>+1:</strong> The damage increases by 2d6.</p>'
        end

        it "should put each heightened entry on its own line" do
          expect(card('spell:Dragon Wings')[:after]).to eq(
            '<p><strong>5th:</strong> Your fly Speed increases.<br><strong>6th:</strong> You also gain resistance.</p>'
          )
        end

        it "should take its rarity out of the traits" do
          found = card('spell:Dragon Wings')

          expect(found[:rarity]).to eq 'uncommon'
          expect(found[:traits]).to eq [ 'Concentrate' ]
        end

        it "should link an italic spell name in its text" do
          found = card('spell:Dragon Wings')

          expect(found[:body]).to include 'data-pf2-key="spell:Fireball"'
          expect(found[:links]).to eq [ 'spell:Fireball' ]
        end

        it "should call a cantrip a cantrip with its rank, 1 unless the data gives another, and a focus spell a focus spell" do
          expect(card('spell:Shield')[:label]).to eq 'Cantrip 1'
          expect(Lookup::SpellCard.label('base_level' => 'cantrip', 'cantrip_rank' => 7, 'traits' => [ 'cantrip', 'composition' ]))
            .to eq 'Cantrip 7'
          expect(card('spell:Lay on Hands')[:label]).to eq 'Focus 1'
        end

        it "should put a range of actions on a Cast line, as two icons" do
          found = card('spell:Force Barrage')

          expect(found[:actions]).to eq ''
          expect(stat(found, 'Cast')).to match(/1action-w.webp.* to .*3action-w.webp/)
        end

        it "should say or for a choice of two costs" do
          expect(stat(card('spell:Soothe'), 'Cast')).to match(/1action-w.webp.* or .*2action-w.webp/)
        end

        it "should put a casting time on a Cast line after the traditions" do
          found = card('spell:Augury')

          expect(found[:actions]).to eq ''
          expect(found[:stats].first(2)).to eq [ [ 'Traditions', 'divine' ], [ 'Cast', '10 minutes' ] ]
        end

        it "should have no Cast line for a single action" do
          expect(stat(card('spell:Fireball'), 'Cast')).to be_nil
        end
      end

      describe "a feat" do
        it "should lift a Trigger line out of its text" do
          found = card('feat:Shield Block')

          expect(found[:label]).to eq 'Feat 1'
          expect(stat(found, 'Trigger')).to eq 'While you have your shield raised, you would take damage.'
          expect(found[:body]).to eq '<p>You snap your shield in place.</p>'
        end

        it "should take its action cost from its action row" do
          expect(card('feat:Shield Block')[:actions]).to include 'react-w.webp'
          expect(card('feat:Battle Medicine')[:actions]).to include '1action-w.webp'
        end

        it "should take its action cost from its own field first" do
          expect(card('feat:Hidden Network')[:actions]).to include 'freeact-w.webp'
        end

        it "should lift several lines joined by semicolons" do
          found = card('feat:Reactive Shield')

          expect(stat(found, 'Frequency')).to eq 'once per day'
          expect(stat(found, 'Requirements')).to eq 'You are wielding a shield.'
          expect(found[:body]).to eq '<p>You raise it.</p>'
        end

        it "should list prerequisites in feat/info's words, linking feats" do
          expect(stat(card('feat:Reactive Shield'), 'Prerequisites')).to eq(
            '<a class="pf2-card-link" href="/pf2/compendium/feat/Shield%20Block" data-pf2-key="feat:Shield Block">Shield Block</a>; ' \
            'expert in Athletics'
          )
        end

        it "should link the longest feat name in a phrase" do
          linked = Lookup::FeatCard.link_names('Shield Block or Shield Block Plus', 'feat', [ 'Shield Block', 'Shield Block Plus' ])

          expect(linked).to eq(
            '<a class="pf2-card-link" href="/pf2/compendium/feat/Shield%20Block" data-pf2-key="feat:Shield Block">Shield Block</a> or Shield Block Plus'
          )
        end

        it "should link a focus spell it asks for" do
          prereqs = Lookup::FeatCard.prerequisites('prereq' => { 'level' => 2, 'focus_spell' => [ 'Force Barrage' ] })

          expect(prereqs).to include 'data-pf2-key="spell:Force Barrage">force barrage</a> focus spell'
        end

        it "should read uncommon: true as its rarity" do
          expect(card('feat:Hidden Network')[:rarity]).to eq 'uncommon'
        end
      end

      describe "an item" do
        it "should show a weapon's stats" do
          found = card('item:Adze')

          expect(found[:label]).to eq 'Item 0'
          expect(found[:stats]).to eq [
            [ 'Price', '1 gp' ], [ 'Bulk', '2' ], [ 'Hands', '2' ], [ 'Damage', '1d10 S' ],
            [ 'Category', 'Martial' ], [ 'Group', 'Axe' ]
          ]
        end

        it "should show an item with no text as stats only" do
          found = card('item:Chalk')

          expect(found[:body]).to eq ''
          expect(found[:after]).to eq ''
          expect(found[:stats]).to eq [ [ 'Price', '1 cp' ], [ 'Bulk', '—' ] ]
        end

        it "should show an armor's stats" do
          found = card('item:Breastplate')

          expect(stat(found, 'AC Bonus')).to eq '+4'
          expect(stat(found, 'Dex Cap')).to eq '+1'
          expect(stat(found, 'Strength')).to eq '+3'
          expect(stat(found, 'Check Penalty')).to eq '−2'
          expect(stat(found, 'Speed Penalty')).to eq '−5 feet'
        end

        it "should show a shield's Hit Points and Broken Threshold" do
          found = card('item:Buckler')

          expect(stat(found, 'Bulk')).to eq 'L'
          expect(stat(found, 'HP (BT)')).to eq '6 (3)'
        end

        it "should link a staff's spells by rank" do
          found = card('item:Animal Staff')

          expect(stat(found, 'Damage')).to eq '1d4 B (1d8 two-handed)'
          expect(stat(found, 'Spells')).to match(/<strong>Cantrip<\/strong> <a [^>]+>know the way<\/a>; <strong>1st<\/strong> <a [^>]+>force barrage<\/a>/)
          expect(found[:links]).to eq [ 'spell:Know the Way', 'spell:Force Barrage' ]
        end

        it "should name a weapon's fundamental runes" do
          found = card('item:Bloodletting Kukri')

          expect(found[:rarity]).to eq 'uncommon'
          expect(found[:links]).to eq [ 'item:+1 Weapon Potency', 'item:Striking' ]
        end

        it "should show a bomb's damage" do
          found = card("item:Alchemist's Fire (Lesser)")

          expect(stat(found, 'Damage')).to eq '1d8 fire, 1 persistent fire, 1 fire splash'
          expect(stat(found, 'Range')).to eq '20 feet'
        end

        it "should show a poison's activation and affliction" do
          found = card('item:Giant Centipede Venom')

          expect(found[:actions]).to include '2action-w.webp'
          expect(found[:after]).to eq '<p>Saving Throw DC 17 Fortitude<br>Stage 1 1d4 poison damage (1 round)</p>'
        end

        it "should show a container's capacity" do
          expect(stat(card('item:Backpack'), 'Capacity')).to eq "4 Bulk; the first 2 Bulk inside doesn't count against your Bulk limit"
        end

        it "should show a rune's usage" do
          expect(stat(card('item:Quickstrike'), 'Usage')).to eq 'etched onto a melee weapon'
          expect(stat(card('item:Striking'), 'Usage')).to eq 'etched onto a weapon'
        end

        it "should make one card of an item in two tables, with stats from the first and text from the other" do
          found = card('item:Beacon Shot')

          expect(found[:label]).to eq 'Item 3'
          expect(stat(found, 'Price')).to eq '10 gp'
          expect(found[:body]).to include 'The shaft sparks.'
        end

        it "should turn Foundry's activation letter into an icon" do
          expect(card('item:Beacon Shot')[:body]).to include '<strong>Activate</strong> <img class="pf2-action" src="/game/uploads/theme_images/1action-w.webp"'
        end

        it "should link a wand's spell" do
          expect(stat(card('item:Wand of Shardstorm (1st-Rank Spell)'), 'Spell')).to match(/>force barrage<\/a> \(1st rank\)/)
        end

        it "should build a wand of any spell from its template" do
          found = card('item:wand of fireball (rank 3)')

          expect(found[:name]).to eq 'Wand of Fireball (rank 3)'
          expect(found[:label]).to eq 'Item 7'
          expect(stat(found, 'Price')).to eq '360 gp'
          expect(found[:links]).to eq [ 'spell:Fireball', 'item:Magic Wand' ]
        end

        it "should not build a wand at a rank its template has no row for" do
          expect(card('item:Wand of Fireball (rank 2)')[:missing]).to be true
        end

        it "should list each spell item template once, with its prices by rank" do
          found = card('item:Magic Wand')

          expect(found[:label]).to eq 'Item 3+'
          expect(found[:after]).to include '<td>3rd</td><td>7</td><td>360 gp</td>'
        end

        it "should give a dragon's version of an item its dragon" do
          expect(stat(card('item:Dragonplate (Avarice)'), 'Dragon')).to eq 'Avarice: occult, poison, Fortitude, cone'
        end

        it "should list a dragon family once more, with every version's dragon" do
          found = card('item:Dragonplate')

          expect(found[:label]).to eq 'Item 16'
          expect(stat(found, 'Dragon')).to be_nil
          expect(found[:after]).to include '<th>Dragon</th><th>Tradition</th><th>Breath Damage</th><th>Save</th><th>Breath</th>'
          expect(found[:after]).to include '>Brine</a></td><td>primal</td><td>bludgeoning</td><td>Reflex</td><td>line</td>'
          expect(found[:links]).to eq [ 'item:Dragonplate (Avarice)', 'item:Dragonplate (Brine)' ]
        end

        it "should not make a family of an item with one version, or of a bracket that isn't a dragon" do
          rows = Lookup.index['rows'].map { |row| row[1] }

          expect(rows).to include 'Dragonplate'
          expect(rows).not_to include "Alchemist's Fire"
        end

        describe "in two tables" do
          it "should accept the pairs the merge covers" do
            tables = [ [ 'pf2e_consumables', 'consumable', { 'Arrow' => {} } ], [ 'pf2e_magicitem', 'magic item', { 'Arrow' => {} } ] ]

            expect(Lookup::ItemCard.duplicates(tables)).to eq({})
          end

          it "should name any other pair" do
            tables = [ [ 'pf2e_weapons', 'weapon', { 'Club' => {} } ], [ 'pf2e_gear', 'gear', { 'Club' => {} } ] ]

            expect(Lookup::ItemCard.duplicates(tables)).to eq('Club' => [ 'pf2e_weapons', 'pf2e_gear' ])
          end

          it "should find no uncovered duplicate in the game's item tables" do
            tables = Lookup::ItemCard::TABLES.map do |section, category|
              [ section, category, YAML.load_file("game/config/#{section}.yml")[section] ]
            end

            expect(Lookup::ItemCard.duplicates(tables)).to eq({})
          end
        end
      end

      describe "an action" do
        it "should have no label, and lift its Trigger and Requirements" do
          found = card('action:Aid')

          expect(found[:label]).to eq ''
          expect(found[:actions]).to include 'react-w.webp'
          expect(stat(found, 'Trigger')).to eq 'An ally is about to act.'
          expect(stat(found, 'Requirements')).to eq 'You have prepared to help.'
        end

        it "should bold each degree of success and drop Foundry's effect line" do
          expect(card('action:Aid')[:body]).to eq(
            '<p>You help.<br><strong>Critical Success</strong> You grant a +2 circumstance bonus.<br>' \
            '<strong>Success</strong> You grant a +1 bonus.</p>'
          )
        end

        it "should lift a Cost line that comes before its Requirements" do
          found = card('action:Quick Tincture')

          expect(stat(found, 'Cost')).to eq '1 versatile vial'
          expect(stat(found, 'Requirements')).to eq 'You have a free hand.'
          expect(found[:body]).to eq '<p>You brew.</p>'
        end

        it "should put its frequency in words" do
          expect(stat(card('action:Demoralize'), 'Frequency')).to eq 'once every 10 minutes'
        end

        it "should put a range of actions on an Actions line, as two icons" do
          found = card('action:Drive')

          expect(found[:actions]).to eq ''
          expect(stat(found, 'Actions')).to match(/1action-w.webp.* to .*3action-w.webp/)
        end

        it "should have no Actions line for a single action" do
          expect(stat(card('action:Demoralize'), 'Actions')).to be_nil
        end

        it "should leave out a feat's action row, which is the feat's card" do
          expect(card('action:Battle Medicine')[:missing]).to be true
        end
      end

      describe "a condition" do
        it "should show its name and rules text, with no label, icons, traits or stat lines" do
          found = card('condition:Frightened')

          expect(found).to include(:name => 'Frightened', :kind => 'condition', :label => '', :actions => '',
                                   :rarity => 'common', :traits => [], :stats => [])
          expect(found[:body]).to eq '<p>You&#39;re gripped by fear. You take a status penalty equal to this value.</p><p>It decreases by 1.</p>'
        end

        it "should show a condition with no value the same way" do
          expect(card('condition:Prone')[:body]).to eq '<p>You&#39;re lying on the ground. You are off-guard.</p>'
        end

        it "should be found by its name in any case" do
          expect(card('condition:prone')[:name]).to eq 'Prone'
        end

        it "should fall back on its one-line summary when it has no rules text" do
          expect(card('condition:Controlled')[:body]).to eq '<p>You are no longer in control of your own actions.</p>'
        end
      end

      describe "a minion" do
        it "should show a companion type's template, as the book prints it" do
          found = card('minion:Scorpion')

          expect(found).to include(:kind => 'minion', :label => 'Animal Companion', :actions => '', :rarity => 'common',
                                   :traits => [ 'Animal', 'Minion' ])
          expect(found[:stats].map(&:first)).to eq [ 'Size', 'Melee', 'Str', 'Hit Points', 'Skill', 'Senses', 'Speed',
                                                    'Special', 'Support Benefit', 'Advanced Maneuver' ]
          expect(stat(found, 'Str')).to eq '+3, <strong>Dex</strong> +1, <strong>Con</strong> +2, <strong>Int</strong> −4, ' \
                                           '<strong>Wis</strong> +1, <strong>Cha</strong> +0'
          expect(stat(found, 'Advanced Maneuver')).to eq 'Grab and Sting'
          expect(stat(found, 'Speed')).to eq '40 feet, climb 20 feet'
          expect(stat(found, 'Support Benefit')).to eq 'Your foe takes <strong>poison</strong>.'
          expect(stat(found, 'Melee')).to eq "#{Lookup::Text.icon('1')} stinger, <strong>Damage</strong> 1d6 piercing plus 1d4 poison<br>" \
                                             "#{Lookup::Text.icon('1')} pincer (agile), <strong>Damage</strong> 1d6 slashing"
        end

        it "should put its advanced maneuver in its text, with its actions, traits and requirements" do
          body = card('minion:Scorpion')[:body]

          expect(body).to start_with "<p><strong>Grab and Sting</strong> #{Lookup::Text.icon('2')} (attack)</p>"
          expect(body).to include '<strong>Requirements</strong> It is adjacent.'
        end

        it "should show a chosen size, the mount special and a maneuver's frequency, and leave out what the type lacks" do
          found = card('minion:Horse')

          expect(stat(found, 'Size')).to eq 'Medium or Large'
          expect(stat(found, 'Special')).to eq 'Mount.'
          expect(stat(found, 'Str')).to start_with '+0, <strong>Dex</strong> +0'
          expect(found[:stats].map(&:first)).not_to include 'Senses'
          expect(found[:body]).to include '<p><strong>Frequency</strong> once per hour</p>'
        end

        it "should link the conditions and actions its text names" do
          found = card('minion:Horse')
          link = ->(kind, name, text) { "<a class=\"pf2-card-link\" href=\"/pf2/compendium/#{kind}/#{name}\" data-pf2-key=\"#{kind}:#{name}\">#{text}</a>" }

          expect(stat(found, 'Support Benefit')).to eq "The foe becomes #{link.call('condition', 'Frightened', 'frightened 1')}."
          expect(found[:body]).to include "<p>It runs, then #{link.call('action', 'Demoralize', 'Demoralizes')}.</p>"
        end

        it "should link a condition in any case and an action only as rules text writes one" do
          link = ->(kind, name, text) { "<a class=\"pf2-card-link\" href=\"/pf2/compendium/#{kind}/#{name}\" data-pf2-key=\"#{kind}:#{name}\">#{text}</a>" }
          html = Lookup::Text.link_rules('<p>It falls PRONE and is Frightened 2. It can aid you, or Aid you, or use Badger Aid. ' \
                                         '<a href="/x">Prone</a> <strong>Demoralize</strong></p>')

          expect(html).to eq "<p>It falls #{link.call('condition', 'Prone', 'PRONE')} and is #{link.call('condition', 'Frightened', 'Frightened 2')}. " \
                             "It can aid you, or #{link.call('action', 'Aid', 'Aid')} you, or use Badger Aid. " \
                             "<a href=\"/x\">Prone</a> <strong>#{link.call('action', 'Demoralize', 'Demoralize')}</strong></p>"
        end

        it "should show a stage and a specialization as their text" do
          stage = card('minion:Mature Animal Companion')
          special = card('minion:Auspice')

          expect(stage).to include(:label => 'Advancement', :traits => [], :stats => [])
          expect(stage[:body]).to eq '<p>It grows.</p><ul class="pf2-card-list"><li>It gets stronger.</li></ul>'
          expect(special).to include(:label => 'Specialization')
          expect(stat(special, 'Only For')).to eq 'Auspicious Mount'
          expect(card('minion:Racer')[:stats]).to eq []
        end

        it "should list each with its part as its tag, and only a type's rarity and traits" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'minion', 'Scorpion', nil, nil, 'common', [ 'animal', 'minion' ], [ 'animal companion' ] ]
          expect(rows).to include [ 'minion', 'Riding Drake', nil, nil, 'uncommon', [ 'dragon', 'minion' ], [ 'animal companion' ] ]
          expect(rows).to include [ 'minion', 'Mature Animal Companion', nil, nil, 'common', [], [ 'companion advancement' ] ]
          expect(rows).to include [ 'minion', 'Auspice', nil, nil, 'common', [], [ 'specialization' ] ]
        end
      end

      describe "a name the game doesn't have" do
        it "should say so" do
          found = card('spell:Fireballl')

          expect(found).to include(:key => 'spell:Fireballl', :missing => true)
          expect(found[:message]).to eq 'pf2e.lookup_missing Fireballl'
        end

        it "should give an old name's new one" do
          found = card('spell:magic missile')

          expect(found).to include(:renamed_to => 'spell:Force Barrage', :name => 'Force Barrage')
          expect(found[:message]).to eq 'pf2e.lookup_renamed Magic Missile/Force Barrage'
        end

        it "should call a removed name missing" do
          expect(card('spell:Gone Spell')[:missing]).to be true
        end

        it "should call an unknown kind missing" do
          expect(card('creature:Goblin')[:missing]).to be true
        end
      end

      describe "the index" do
        it "should list each entry as a compact row" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'spell', 'Fireball', 3, '2', 'common', [ 'concentrate', 'fire', 'manipulate' ], [ 'arcane', 'primal' ] ]
          expect(rows).to include [ 'feat', 'Battle Medicine', 1, '1', 'common', [ 'healing', 'manipulate' ], [ 'skill', 'general' ] ]
          expect(rows).to include [ 'item', 'Animal Staff', 4, nil, 'common', [ 'magical', 'staff', 'two-handed' ], [ 'weapon', 'staff' ] ]
          expect(rows).to include [ 'item', 'Magic Wand', 3, nil, 'common', [ 'magical', 'wand' ], [ 'magic item' ] ]
          expect(rows).to include [ 'action', 'Aid', nil, 'r', 'common', [], [ 'interaction' ] ]
          expect(rows).to include [ 'condition', 'Frightened', nil, nil, 'common', [], [] ]
        end

        it "should tag a rune with what it's etched on" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'item', 'Quickstrike', 16, nil, 'rare', [ 'magical' ], [ 'rune', 'weapon-rune' ] ]
          expect(rows).to include [ 'item', '+1 Weapon Potency', 2, nil, 'common', [], [ 'rune', 'weapon-rune' ] ]
          expect(Lookup::ItemCard.rune_tag('light-or-medium-nonmetal-armor')).to eq 'armor-rune'
          expect(Lookup::ItemCard.rune_tag('shield')).to eq 'shield-rune'
          expect(Lookup::ItemCard.rune_tag(nil)).to be_nil
        end

        it "should tag a weapon or armor as base gear or a specific item, and a staff as neither" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'item', 'Adze', 0, nil, 'common', [ 'forceful', 'sweep' ], [ 'weapon', 'base-weapon' ] ]
          expect(rows).to include [ 'item', 'Bloodletting Kukri', 6, nil, 'uncommon', [ 'agile' ], [ 'weapon', 'specific-weapon' ] ]
          expect(rows).to include [ 'item', 'Breastplate', 0, nil, 'common', [], [ 'armor', 'base-armor' ] ]
          expect(rows).to include [ 'item', 'Dragonplate (Avarice)', 16, nil, 'uncommon', [ 'magical' ], [ 'armor', 'specific-armor' ] ]
          expect(rows).to include [ 'item', 'Animal Staff', 4, nil, 'common', [ 'magical', 'staff', 'two-handed' ], [ 'weapon', 'staff' ] ]
        end

        it "should tag magical and precious-material ammunition, and nothing else, as ammunition" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'item', 'Beacon Shot', 3, nil, 'common', [ 'consumable', 'magical' ],
                                    [ 'consumable', 'ammunition', 'magical-ammunition' ] ]
          expect(rows).to include [ 'item', 'Silver Ammunition (Low-Grade)', 2, nil, 'common', [ 'consumable' ], [ 'consumable', 'ammunition' ] ]
          expect(rows).to include [ 'item', 'Giant Centipede Venom', 1, '2', 'common', [ 'poison' ], [ 'consumable' ] ]
        end

        it "should tag a magic item held or worn, by its usage, and a rune by what it's etched on instead" do
          rows = Lookup.index['rows']

          expect(rows).to include [ 'item', 'Skeleton Key', 5, nil, 'common', [ 'magical' ], [ 'magic item', 'held' ] ]
          expect(rows).to include [ 'item', 'Coyote Cloak', 3, nil, 'common', [ 'invested', 'magical' ], [ 'magic item', 'worn' ] ]
          expect(Lookup::ItemCard.tags('_category' => 'rune', 'usage' => 'worn')).to eq [ 'rune' ]
          expect(Lookup::ItemCard.tags('_category' => 'magic item', 'usage' => 'etched-onto-a-weapon')).to eq [ 'magic item' ]
        end

        it "should tag an assistive item as mundane or as one only the RPP spend gives, in whatever table" do
          tags = ->(details) { Lookup::ItemCard.tags(details) }

          expect(tags.('_category' => 'assistive item', 'level' => 0)).to eq [ 'assistive item', 'mundane-assistive' ]
          expect(tags.('_category' => 'assistive item', 'level' => 1, 'assistive_spend' => true)).to eq [ 'assistive item', 'assistive-spend' ]
          expect(tags.('_category' => 'weapon', 'level' => 10, 'traits' => [ 'Magical' ], 'assistive_spend' => true)).to eq(
            [ 'weapon', 'specific-weapon', 'assistive-spend' ])
          expect(tags.('_category' => 'weapon', 'level' => 0, 'traits' => [])).to eq [ 'weapon', 'base-weapon' ]
        end

        it "should judge base gear and specific items by runes, material, the magical trait, and level" do
          tag = ->(details) { Lookup::ItemCard.gear_tag(details) }

          expect(tag.('_category' => 'armor', 'level' => 2, 'traits' => [ 'bulwark' ])).to eq 'base-armor'
          expect(tag.('_category' => 'weapon', 'level' => 1, 'traits' => [ 'Deadly (d10)' ])).to eq 'base-weapon'
          expect(tag.('_category' => 'weapon', 'level' => 0, 'traits' => [ 'Magical' ])).to eq 'specific-weapon'
          expect(tag.('_category' => 'weapon', 'level' => 5, 'traits' => [ 'Rare', 'Intelligent' ])).to eq 'specific-weapon'
          expect(tag.('_category' => 'weapon', 'level' => 2, 'unarmed_runes' => { 'fundamental' => { 'potency' => 1 } })).to eq 'specific-weapon'
          expect(tag.('_category' => 'armor', 'level' => 13, 'material' => { 'name' => 'Dawnsilver' })).to eq 'specific-armor'
          expect(tag.('_category' => 'weapon', 'level' => 0, 'traits' => [ 'Magical' ], 'staff' => { 'of' => 'Makeshift Staff' })).to be_nil
          expect(tag.('_category' => 'shield', 'level' => 0)).to be_nil
        end

        it "should put every cantrip at 0, before rank 1, with its own rank last" do
          expect(Lookup.index['rows']).to include [ 'spell', 'Shield', 0, '1', 'common', [ 'cantrip', 'force' ], [ 'arcane' ], 1 ]
          row = Lookup::SpellCard.row('Song of Marching', 'base_level' => 'cantrip', 'cantrip_rank' => 3, 'traits' => [ 'cantrip' ])
          expect(row[2]).to eq 0
          expect(row[7]).to eq 3
          expect(Lookup::SpellCard.row('Fireball', 'base_level' => 3, 'traits' => [ 'fire' ]).size).to eq 7
        end

        it "should code a long casting time, a range and a choice" do
          expect(Lookup.action_code('10 minutes')).to eq 'long'
          expect(Lookup.action_code('1 to 3')).to eq '1-3'
          expect(Lookup.action_code('1 or 2')).to eq '1/2'
        end

        it "should be built once and kept" do
          expect(Lookup::SpellCard).to receive(:entries).once.and_call_original

          first = Lookup.index
          expect(Lookup.index).to equal first
        end

        it "should be built again after the config reloads" do
          first = Lookup.index
          LookupConfigHandler.new.on_event(double)

          expect(Lookup.index).not_to equal first
          expect(Lookup.index['version']).to eq first['version']
        end

        it "should change its version when an entry changes" do
          first = Lookup.version
          changed = LOOKUP_CONFIG.merge('pf2e_gear' => { 'Chalk' => { 'bulk' => 0, 'level' => 1, 'price' => 1, 'traits' => [] } })
          allow(Global).to receive(:read_config) do |section, key = nil|
            key.nil? ? changed[section] : (changed[section] || {})[key]
          end

          Lookup.clear!

          expect(Lookup.version).not_to eq first
        end
      end

      describe "the web requests" do
        def request(args, enactor = nil)
          double(:args => args, :enactor => enactor)
        end

        it "should send every row, then nothing to a caller with the same version" do
          first = PF2LookupHandler.new.handle(request({}))

          expect(first[:rows].size).to eq Lookup.index['rows'].size
          expect(PF2LookupHandler.new.handle(request('version' => first[:version]))).to eq(:version => first[:version], :unchanged => true)
        end

        it "should send several cards at once, no more than twenty" do
          keys = [ 'spell:Fireball', 'feat:Shield Block' ] + (1..30).map { |i| "item:Nothing #{i}" }
          cards = PF2CardHandler.new.handle(request('keys' => keys))[:cards]

          expect(cards.size).to eq 20
          expect(cards.first[:name]).to eq 'Fireball'
        end

        it "should refuse a visitor who isn't logged in when the game turns that off" do
          allow(Global).to receive(:read_config).with('pf2e', 'lookup_anonymous').and_return(false)

          expect(PF2CardHandler.new.handle(request('key' => 'spell:Fireball'))).to eq(:error => 'pf2e.lookup_login ')
        end
      end

      describe "text" do
        it "should escape HTML, drop colour codes and keep code" do
          expect(Lookup::Text.to_html('%xh<b>Use</b>%xn `cast <spell>`')).to eq '<p>&lt;b&gt;Use&lt;/b&gt; <code>cast &lt;spell&gt;</code></p>'
        end

        it "should bold a skill action's sample tasks heading and its ranks, with leaders on" do
          html = Lookup::Text.to_html('Sample Balance Tasks%rUntrained tangled roots%rMaster tightrope', :leaders => true)

          expect(html).to eq '<p><strong>Sample Balance Tasks</strong><br><strong>Untrained</strong> tangled roots<br>' \
                             '<strong>Master</strong> tightrope</p>'
        end

        it "should start a paragraph at the sample tasks heading, apart from the degrees of success" do
          html = Lookup::Text.to_html('Failure You fall.%rSample Balance Tasks%rUntrained tangled roots', :leaders => true)

          expect(html).to eq '<p><strong>Failure</strong> You fall.</p><p><strong>Sample Balance Tasks</strong><br>' \
                             '<strong>Untrained</strong> tangled roots</p>'
        end

        it "should make paragraphs and icons" do
          expect(Lookup::Text.to_html('One [1]%r%rTwo')).to eq '<p>One <img class="pf2-action" src="/game/uploads/theme_images/1action-w.webp" alt="One action"></p><p>Two</p>'
        end

        it "should make a table of rows, with an all-bold first row as its heading" do
          html = Lookup::Text.to_html('Roll it.%r**d20** | **Effect**%r**1** | *slow* affects the target.%r**2** | Nothing.%rDone.')

          expect(html).to eq '<p>Roll it.</p><div class="pf2-card-table-wrap"><table class="pf2-card-table">' \
                             '<thead><tr><th>d20</th><th>Effect</th></tr></thead><tbody>' \
                             '<tr><td><strong>1</strong></td><td><em>slow</em> affects the target.</td></tr>' \
                             '<tr><td><strong>2</strong></td><td>Nothing.</td></tr></tbody></table></div><p>Done.</p>'
        end

        it "should give a table with no bold first row no heading" do
          html = Lookup::Text.to_html('Acting | visual%rDance | move')

          expect(html).to eq '<div class="pf2-card-table-wrap"><table class="pf2-card-table"><tbody>' \
                             '<tr><td>Acting</td><td>visual</td></tr><tr><td>Dance</td><td>move</td></tr></tbody></table></div>'
        end

        it "should leave a lone line with a bar in it as text" do
          expect(Lookup::Text.to_html('One%rA | B%rTwo')).to eq '<p>One<br>A | B<br>Two</p>'
        end

        it "should make a list of lines that open with a dash" do
          html = Lookup::Text.to_html('Choose one.%r- **Stabilize** Roll.%r- **Stop Bleeding** Roll again.%rDone.')

          expect(html).to eq '<p>Choose one.</p><ul class="pf2-card-list"><li><strong>Stabilize</strong> Roll.</li>' \
                             '<li><strong>Stop Bleeding</strong> Roll again.</li></ul><p>Done.</p>'
        end

        it "should not bold a leader that is a table row's first cell" do
          html = Lookup::Text.to_html('**Rank** | **DC**%rTrained | 15%rExpert | 20', :leaders => true)

          expect(html).to include '<td>Trained</td><td>15</td>'
          expect(html).to include '<td>Expert</td><td>20</td>'
        end

        it "should leave a dash inside a line as text" do
          expect(Lookup::Text.to_html('One - two%r-three')).to eq '<p>One - two<br>-three</p>'
        end

        it "should show Administer First Aid's two uses as a list on its card" do
          aid = YAML.load_file('game/config/pf2e_actions.yml')['pf2e_actions']['Administer First Aid']
          html = Lookup::Text.to_html(aid['description'], :leaders => true)

          expect(html).to include '<ul class="pf2-card-list"><li><strong>Stabilize</strong> Attempt'
          expect(html).to include '<li><strong>Stop Bleeding</strong> Attempt'
          expect(html).to include '<p><strong>Success</strong> If you'
        end

        it "should show Perform's performances as a table on its card" do
          perform = YAML.load_file('game/config/pf2e_actions.yml')['pf2e_actions']['Perform']
          html = Lookup::Text.to_html(perform['description'], :leaders => true)

          expect(html).to include '<th>Performance</th><th>Additional Traits</th><th>Examples</th>'
          expect(html.scan('<tr>').size).to eq 10
          expect(html).to include '<strong>Critical Success</strong>'
        end
      end

      describe "Craft's house rule" do
        it "should keep Ea's narrative and commission crafting in pf2e_actions.yml, with no days of progress" do
          craft = YAML.load_file('game/config/pf2e_actions.yml')['pf2e_actions']['Craft']

          expect(craft['description']).to include '**Narrative crafting**', '**Commission crafting**'
          expect(craft['description']).not_to include 'additional day'
          expect(craft['check']['notes'].values_at('criticalSuccess', 'success')).to eq [ 'Your attempt is successful.' ] * 2
        end
      end

      describe "prices and Bulk" do
        it "should write copper in coins" do
          expect(Lookup.price(150_000)).to eq '1,500 gp'
          expect(Lookup.price(355)).to eq '3 gp, 5 sp, 5 cp'
          expect(Lookup.price(0)).to be_nil
        end

        it "should write light Bulk as L" do
          expect(Lookup.bulk(0.1)).to eq 'L'
          expect(Lookup.bulk(0)).to eq '—'
          expect(Lookup.bulk(3)).to eq '3'
        end
      end
    end
  end
end
