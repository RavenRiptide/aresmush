require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The wiki tags that draw from the Pathfinder Compendium. Each runs over a page's HTML after the Markdown, as the
    # wiki runs its extensions: every match of its regex replaced by what `parse` gives.
    describe WikiTags do

      WIKI_CONFIG = {
        'pf2e_spells' => {
          'Fireball' => { 'base_level' => 3, 'traits' => [ 'fire' ], 'tradition' => [ 'arcane', 'primal' ], 'actions' => 2,
                          'effect' => 'A blast of fire.', 'heighten' => '**+1:** More fire.' },
          'Haste' => { 'base_level' => 3, 'traits' => [], 'tradition' => [ 'arcane' ], 'actions' => 2, 'effect' => 'Faster.' },
          'Light' => { 'base_level' => 'cantrip', 'traits' => [ 'cantrip', 'light' ], 'tradition' => [ 'arcane', 'divine' ],
                       'actions' => 2, 'effect' => 'Glow.' },
          'Allegro' => { 'base_level' => 'cantrip', 'cantrip_rank' => 7, 'traits' => [ 'cantrip', 'composition' ],
                         'actions' => 1, 'effect' => 'Faster ally.' },
          'Augury' => { 'base_level' => 2, 'traits' => [ 'uncommon', 'prediction' ], 'tradition' => [ 'divine' ],
                        'actions' => '10 minutes', 'effect' => 'A glimpse.' },
          'Force Barrage' => { 'base_level' => 1, 'traits' => [ 'force' ], 'tradition' => [ 'arcane' ], 'actions' => '1 to 3',
                               'effect' => 'Darts.' }
        },
        'pf2e_feats' => {
          'Cat Fall' => { 'feat_type' => [ 'Skill', 'General' ], 'assoc_skill' => 'Acrobatics',
                          'prereq' => { 'level' => 1 }, 'shortdesc' => 'Land softly.' },
          'Kip Up' => { 'feat_type' => [ 'Skill', 'General' ], 'assoc_skill' => 'Acrobatics',
                        'prereq' => { 'level' => 7 }, 'shortdesc' => 'Stand up.' },
          'Recognize Spell' => { 'feat_type' => [ 'Skill', 'General' ], 'assoc_skill' => [ 'Arcana', 'Nature' ],
                                 'prereq' => { 'level' => 1 }, 'shortdesc' => 'Know a spell.' },
          'Assurance' => { 'feat_type' => [ 'Skill', 'General' ], 'prereq' => { 'level' => 1 }, 'shortdesc' => 'Steady.' }
        },
        'pf2e_actions' => {
          'Balance' => { 'from' => 'action', 'type' => 'action', 'cost' => 1, 'traits' => [ 'move' ], 'description' => 'Walk a beam.' },
          'Squeeze' => { 'from' => 'action', 'type' => 'action', 'cost' => 1, 'traits' => [ 'move' ], 'description' => 'Fit through.' },
          'Arrest a Fall' => { 'from' => 'action', 'type' => 'reaction', 'traits' => [], 'description' => 'Slow your fall.' },
          'Hide' => { 'from' => 'action', 'type' => 'action', 'cost' => 1, 'traits' => [ 'secret' ], 'description' => 'Hide.' }
        },
        'pf2e_skills' => {
          'Acrobatics' => { 'key_abil' => 'Dexterity',
                            'actions' => { 'untrained' => [ 'Balance' ], 'trained' => [ 'Squeeze' ] } },
          'Stealth' => { 'key_abil' => 'Dexterity', 'actions' => { 'untrained' => [ 'Hide' ] } },
          'Arcana' => { 'key_abil' => 'Intelligence' }
        },
        'pf2e_consumables' => {
          "Alchemist's Fire (Lesser)" => { 'bulk' => 0.1, 'level' => 1, 'price' => 300, 'traits' => [ 'bomb' ] },
          'Energy Breath Potion (Acid, Lesser)' => { 'bulk' => 0.1, 'level' => 1, 'price' => 300, 'traits' => [ 'potion' ] },
          'Energy Breath Potion (Cold, Lesser)' => { 'bulk' => 0.1, 'level' => 1, 'price' => 300, 'traits' => [ 'potion' ] },
          'Alarm Snare' => { 'bulk' => 2, 'level' => 1, 'price' => 300, 'traits' => [ 'consumable', 'Snare', 'trap' ] },
          'Holy Water' => { 'bulk' => 0.1, 'level' => 1, 'price' => 300, 'traits' => [ 'consumable', 'divine', 'holy' ] },
          'Beacon Shot' => { 'bulk' => 0, 'level' => 3, 'price' => 1000, 'traits' => [ 'consumable', 'magical' ], 'ammo' => true }
        },
        'pf2e_renames' => { 'spells' => { 'Magic Missile' => { 'status' => 'renamed', 'to' => 'Force Barrage' } } },
        'pf2e_conditions' => {
          'Frightened' => { 'short_descr' => 'Afraid.', 'value' => true, 'description' => "You're gripped by fear." },
          'Off-Guard' => { 'short_descr' => 'Distracted.', 'value' => false, 'description' => 'You take a -2 penalty to AC.' }
        },
        'pf2e_animal_companions' => {
          'types' => { 'Wolf' => { 'rarity' => 'common', 'traits' => [ 'animal' ], 'size' => 'Small', 'hp' => 6 } },
          'stages' => { 'mature' => { 'description' => 'It grows.' } }
        }
      }.freeze

      before(:each) do
        allow(Global).to receive(:read_config) do |section, key = nil|
          table = WIKI_CONFIG[section]
          key.nil? ? table : (table || {})[key]
        end
        allow(WikiTags).to receive(:t) { |key, args = {}| "#{key}|#{args.values.join('/')}" }
        allow(WikiListTag).to receive(:t) { |key, args = {}| "#{key}|#{args.values.join('/')}" }
        allow(WikiCompendiumTag).to receive(:t) { |key, args = {}| "#{key}|#{args.values.join('/')}" }
        allow(Lookup).to receive(:t) { |key, args = {}| "#{key}|#{args.values.join('/')}" }

        Lookup.clear!
      end

      after(:each) { Lookup.clear! }

      def render(html)
        WikiTags::EXTENSIONS.reduce(html) do |text, tag|
          text.gsub(tag.regex) { tag.parse(Regexp.last_match) }
        end
      end

      describe "pf2" do
        it "should draw the full card, taking the paragraph around it" do
          html = render('<p>[[pf2 spell=Fireball]]</p>')

          expect(html).to start_with '<div class="pf2-card"><div class="pf2-card-head"><h4 class="pf2-card-name">Fireball <img'
          expect(html).to include '<dt>Traditions</dt><dd>arcane, primal</dd>'
          expect(html).to include '<div class="pf2-card-after"><h5>Heightened</h5><p><strong>+1:</strong> More fire.</p></div>'
          expect(html).to end_with '</div>'
          expect(html).not_to include '<p><div'
        end

        it "should keep the paragraph when the tag shares it with other text" do
          expect(render('<p>See [[pf2 spell=Haste]]</p>')).to start_with '<p>See <div class="pf2-card">'
        end

        it "should be one line, as the wiki's finalizer reads the page by lines" do
          expect(render('[[pf2 spell=Fireball]]')).not_to include "\n"
        end

        it "should link its rarity and traits to the filtered compendium" do
          html = render('[[pf2 spell=Augury]]')

          expect(html).to include '<td class="trait-uncommon"><a href="/pf2/compendium?kind=spell&amp;rarity=uncommon">uncommon</a></td>'
          expect(html).to include '<td class="trait-keyword"><a href="/pf2/compendium?kind=spell&amp;trait=prediction">Prediction</a></td>'
        end

        it "should read a name the wiki turned into entities" do
          expect(render("[[pf2 item=Alchemist&#39;s Fire (Lesser)]]")).to include "Alchemist&#39;s Fire (Lesser) "
        end

        it "should show a box for a name the game doesn't have" do
          expect(render('[[pf2 spell=Fireballl]]')).to eq '<div class="alert alert-danger pf2-wiki-error">pf2e.wiki_missing|spell/Fireballl</div>'
        end

        it "should show a box for an old name, giving the new one" do
          expect(render('[[pf2 spell=magic missile]]')).to eq '<div class="alert alert-danger pf2-wiki-error">pf2e.wiki_renamed|Magic Missile/Force Barrage</div>'
        end

        it "should draw a condition's card, with its name and text only" do
          expect(render('[[pf2 condition=Frightened]]')).to eq(
            '<div class="pf2-card"><div class="pf2-card-head"><h4 class="pf2-card-name">Frightened </h4></div>' \
            '<div class="pf2-card-body"><p>You&#39;re gripped by fear.</p></div></div>'
          )
        end

        it "should show a box for a condition the game doesn't have" do
          expect(render('[[pf2 condition=Scared]]')).to include 'pf2e.wiki_missing|condition/Scared'
        end

        it "should show a box for a tag that specifies nothing" do
          expect(render('[[pf2 creature=Goblin]]')).to include 'pf2e.wiki_no_name|pf2'
        end
      end

      describe "pf2link" do
        it "should link to the card's own page, opened in the page by the portal" do
          expect(render('Cast [[pf2link spell=Haste]] first.')).to eq(
            'Cast <a class="pf2-card-link" href="/pf2/compendium/spell/Haste" data-pf2-key="spell:Haste">Haste</a> first.'
          )
        end

        it "should link a condition, in the case the sentence uses" do
          expect(render('You are [[pf2link condition=off-guard]].')).to eq(
            'You are <a class="pf2-card-link" href="/pf2/compendium/condition/Off-Guard" data-pf2-key="condition:Off-Guard">off-guard</a>.'
          )
        end

        it "should show the text given" do
          expect(render('[[pf2link spell=haste text=hasted]]')).to include '>hasted</a>'
        end

        it "should read quoted text" do
          expect(render('[[pf2link spell=Haste text=&quot;the haste spell&quot;]]')).to include '>the haste spell</a>'
        end

        it "should show an inline box for a name the game doesn't have" do
          expect(render('[[pf2link spell=Hast]]')).to eq '<span class="alert alert-danger pf2-wiki-error">pf2e.wiki_missing|spell/Hast</span>'
        end
      end

      describe "pf2list" do
        it "should list the matches as a table of links, by rank and then name" do
          html = render('<p>[[pf2list kind=spell tradition=arcane]]</p>')

          expect(html).to start_with '<table class="pf2-table pf2-wiki-list"><thead><tr><th>Name</th><th>Rank</th><th>Actions</th><th>Traits</th></tr></thead>'
          expect(html.scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Light', 'Force Barrage', 'Fireball', 'Haste' ]
          expect(html).to include '<td>1</td><td><img class="pf2-action" src="/game/uploads/theme_images/1action-w.webp" alt="One action"> to '
        end

        it "should show a cantrip's rank as Cantrip and its rank" do
          html = render('[[pf2list kind=spell trait=cantrip]]')

          expect(html).to include '>Light</a></td><td>Cantrip 1</td>'
          expect(html).to include '>Allegro</a></td><td>Cantrip 7</td>'
        end

        it "should list conditions by name alone, with no level, actions or traits" do
          expect(render('[[pf2list kind=condition]]')).to eq(
            '<table class="pf2-table pf2-wiki-list"><thead><tr><th>Name</th></tr></thead><tbody>' \
            '<tr><td><a class="pf2-card-link" href="/pf2/compendium/condition/Frightened" data-pf2-key="condition:Frightened">Frightened</a></td></tr>' \
            '<tr><td><a class="pf2-card-link" href="/pf2/compendium/condition/Off-Guard" data-pf2-key="condition:Off-Guard">Off-Guard</a></td></tr>' \
            '</tbody></table>'
          )
        end

        it "should list minions with their traits, and no level or actions" do
          expect(render('[[pf2list kind=minion]]')).to eq(
            '<table class="pf2-table pf2-wiki-list"><thead><tr><th>Name</th><th>Traits</th></tr></thead><tbody>' \
            '<tr><td><a class="pf2-card-link" href="/pf2/compendium/minion/Mature%20Animal%20Companion" ' \
            'data-pf2-key="minion:Mature Animal Companion">Mature Animal Companion</a></td><td></td></tr>' \
            '<tr><td><a class="pf2-card-link" href="/pf2/compendium/minion/Wolf" data-pf2-key="minion:Wolf">Wolf</a></td>' \
            '<td>Animal, Minion</td></tr>' \
            '</tbody></table>'
          )
        end

        it "should draw a minion's card" do
          expect(render('[[pf2 minion=Wolf]]')).to include '<h4 class="pf2-card-name">Wolf </h4>'
        end

        it "should draw every condition as a card with style=cards" do
          expect(render('[[pf2list kind=condition style=cards]]').scan('<div class="pf2-card">').size).to eq 2
        end

        it "should filter by rank, one or a range" do
          expect(render('[[pf2list kind=spell rank=3]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Fireball', 'Haste' ]
          expect(render('[[pf2list kind=spell rank=1-2]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Force Barrage', 'Augury' ]
        end

        it "should list cantrips with rank=cantrip, by their own rank, and leave them out of rank 1" do
          expect(render('[[pf2list kind=spell rank=cantrip]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Light', 'Allegro' ]
          expect(render('[[pf2list kind=spell rank=Cantrip]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Light', 'Allegro' ]
          expect(render('[[pf2list kind=spell rank=1]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Force Barrage' ]
        end

        it "should filter by trait, rarity and action" do
          expect(render('[[pf2list kind=spell trait=fire]]')).to include 'spell:Fireball'
          expect(render('[[pf2list kind=spell rarity=uncommon]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Augury' ]
          expect(render('[[pf2list kind=spell action=3]]').scan(/data-pf2-key="spell:([^"]+)"/).flatten).to eq [ 'Force Barrage' ]
        end

        it "should list a skill's feats with skill=, whether a feat names one skill or several" do
          expect(render('[[pf2list kind=feat skill=Acrobatics]]').scan(/data-pf2-key="feat:([^"]+)"/).flatten).to eq [ 'Cat Fall', 'Kip Up' ]
          expect(render('[[pf2list kind=feat skill=acrobatics level=1]]').scan(/data-pf2-key="feat:([^"]+)"/).flatten).to eq [ 'Cat Fall' ]
          expect(render('[[pf2list kind=feat skill=nature]]').scan(/data-pf2-key="feat:([^"]+)"/).flatten).to eq [ 'Recognize Spell' ]
        end

        it "should list a skill's actions with skill=, as pf2e_skills lists them, and split them with training=" do
          keys = ->(tag) { render(tag).scan(/data-pf2-key="action:([^"]+)"/).flatten }

          expect(keys.call('[[pf2list kind=action skill=Acrobatics]]')).to eq [ 'Balance', 'Squeeze' ]
          expect(keys.call('[[pf2list kind=action skill=acrobatics training=untrained]]')).to eq [ 'Balance' ]
          expect(keys.call('[[pf2list kind=action skill=acrobatics training=Trained]]')).to eq [ 'Squeeze' ]
          expect(keys.call('[[pf2list kind=action training=untrained]]')).to eq [ 'Balance', 'Hide' ]
        end

        it "should say so when a skill lists no actions" do
          expect(render('[[pf2list kind=action skill=arcana]]')).to eq '<p>pf2e.wiki_list_none|actions</p>'
        end

        it "should show a box for skill= on a kind with no skill, training= on any kind but action, or a bad training" do
          expect(render('[[pf2list kind=spell skill=arcana]]')).to include 'pf2e.wiki_bad_filter|pf2list/skill'
          expect(render('[[pf2list kind=feat skill=acrobatics training=trained]]')).to include 'pf2e.wiki_bad_filter|pf2list/training'
          expect(render('[[pf2list kind=action skill=acrobatics training=expert]]')).to include 'pf2e.wiki_bad_training|expert'
        end

        it "should draw full cards with style=cards" do
          html = render('[[pf2list kind=spell rank=3 style=cards]]')

          expect(html).to start_with '<div class="pf2-wiki-cards"><div class="pf2-card">'
          expect(html).to end_with '</div></div>'
          expect(html.scan('<div class="pf2-card">').size).to eq 2
          expect(html).to include 'A blast of fire.'
        end

        it "should say so when nothing matches" do
          expect(render('[[pf2list kind=spell trait=water]]')).to eq '<p>pf2e.wiki_list_none|spells</p>'
        end

        describe "exclude" do
          def spells(tag)
            render(tag).scan(/data-pf2-key="spell:([^"]+)"/).flatten
          end

          it "should leave out the entries it names, split by semicolons, in any case" do
            expect(spells('[[pf2list kind=spell tradition=arcane exclude=Haste]]')).to eq [ 'Light', 'Force Barrage', 'Fireball' ]
            expect(spells('[[pf2list kind=spell tradition=arcane exclude="haste ; LIGHT;"]]')).to eq [ 'Force Barrage', 'Fireball' ]
          end

          it "should leave a name with a comma whole" do
            html = render('[[pf2list kind=item trait=potion exclude="Energy Breath Potion (Acid, Lesser)"]]')

            expect(html.scan(/data-pf2-key="item:([^"]+)"/).flatten).to eq [ 'Energy Breath Potion (Cold, Lesser)' ]
          end

          it "should leave out entries from cards too" do
            expect(render('[[pf2list kind=spell rank=3 style=cards exclude=Fireball]]').scan('<div class="pf2-card">').size).to eq 1
          end

          it "should show a box for a name the list doesn't have, even one the game has" do
            expect(render('[[pf2list kind=spell exclude="Hast"]]')).to include 'pf2e.wiki_bad_exclude|Hast'
            expect(render('[[pf2list kind=spell rank=3 exclude="Haste; Light"]]')).to include 'pf2e.wiki_bad_exclude|Light'
          end

          it "should say so when it leaves nothing" do
            expect(render('[[pf2list kind=spell rank=3 exclude="Fireball; Haste"]]')).to eq '<p>pf2e.wiki_list_none|spells</p>'
          end
        end

        describe "excludecategory" do
          def items(tag)
            render(tag).scan(/data-pf2-key="item:([^"]+)"/).flatten.map { |name| CGI.unescapeHTML(name) }
          end

          it "should leave out entries with any trait it names, split by semicolons, in any case" do
            expect(items('[[pf2list kind=item tradition=consumable excludecategory="potion; SNARE"]]')).to eq(
              [ "Alchemist's Fire (Lesser)", 'Holy Water', 'Beacon Shot' ]
            )
          end

          it "should leave out entries with a tag it names too" do
            expect(items('[[pf2list kind=item tradition=consumable excludecategory="magical-ammunition; potion; snare"]]')).to eq(
              [ "Alchemist's Fire (Lesser)", 'Holy Water' ]
            )
          end

          it "should take a category the game has that this list doesn't" do
            expect(items('[[pf2list kind=item level=3 excludecategory=snare]]')).to eq [ 'Beacon Shot' ]
          end

          it "should work alongside exclude" do
            expect(items('[[pf2list kind=item tradition=consumable exclude="Holy Water" excludecategory="potion; snare"]]')).to eq(
              [ "Alchemist's Fire (Lesser)", 'Beacon Shot' ]
            )
          end

          it "should show a box for a category no entry of the kind has" do
            expect(render('[[pf2list kind=item excludecategory="potion; snares"]]')).to include 'pf2e.wiki_bad_exclude_category|snares/items'
            expect(render('[[pf2list kind=spell excludecategory=potion]]')).to include 'pf2e.wiki_bad_exclude_category|potion/spells'
          end
        end

        it "should show a box for a bad kind, filter, style or level" do
          expect(render('[[pf2list kind=spells]]')).to include 'pf2e.wiki_bad_kind|spells'
          expect(render('[[pf2list kind=spell school=evocation]]')).to include 'pf2e.wiki_bad_filter|pf2list/school'
          expect(render('[[pf2list kind=spell style=grid]]')).to include 'pf2e.wiki_bad_style|grid'
          expect(render('[[pf2list kind=spell rank=high]]')).to include 'pf2e.wiki_bad_level|high'
        end
      end

      describe "the skill actions in pf2e_skills.yml" do
        it "should name only actions the compendium has, as the wiki's skill= filter shows them" do
          skills = YAML.load_file('game/config/pf2e_skills.yml')['pf2e_skills']
          actions = YAML.load_file('game/config/pf2e_actions.yml')['pf2e_actions']
          named = skills.values.flat_map { |details| Hash(details['actions']).values.flatten }.uniq

          expect(named).not_to be_empty
          expect(named.reject { |name| actions.dig(name, 'from') == 'action' }).to eq []
        end
      end

      describe "pf2compendium" do
        it "should link to the compendium with its filters" do
          expect(render('[[pf2compendium kind=spell tradition=Arcane text=&quot;arcane spells in the Pathfinder Compendium&quot;]]')).to eq(
            '<a href="/pf2/compendium?kind=spell&amp;tradition=arcane">arcane spells in the Pathfinder Compendium</a>'
          )
        end

        it "should name the compendium when no text is given" do
          expect(render('[[pf2compendium kind=feat]]')).to eq '<a href="/pf2/compendium?kind=feat">pf2e.wiki_compendium_link|</a>'
        end

        it "should show a box for a filter the compendium doesn't have" do
          expect(render('[[pf2compendium kind=spell school=evocation]]')).to include 'pf2e.wiki_bad_filter|pf2compendium/school'
        end
      end
    end
  end
end
