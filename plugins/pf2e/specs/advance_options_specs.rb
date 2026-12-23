require "plugin_test_loader"
require_relative "support/auto_builder"
require_relative "support/advance_web_driver"

module AresMUSH
  module Pf2e

    # The lists `pf2AdvanceOptions` answers: feats at the level being gained, a class feat's groups, dedications
    # under the two-archetype-feat rule, and the feats a retrain takes.
    describe "the Level Advancement tab's option lists", :dbtest => true do
      include AdvanceWebDriver

      before(:each) { set_up_web }
      after(:each) { @chars.each(&:delete) }

      def plain(text)
        ChargenView.plain(text)
      end

      def names(answer)
        answer[:rows].map { |row| row[:name] }
      end

      def feat(name, *keys)
        Global.read_config('pf2e_feats', name).dig(*keys)
      end

      # Puts the character in the middle of gaining `level` with a class feat open, without climbing to it.
      def gaining(level, held)
        feats = fresh.pf2_feats
        feats = feats.merge('charclass' => Array(feats['charclass']) + held)
        fresh.update(:pf2_level => level - 1, :pf2_feats => feats, :advancing => true, :pf2_advancement => {},
                     :pf2_to_assign => { 'feats' => { 'charclass' => [ 'open' ] } })
      end

      describe "chargen's list during a level-up" do
        it "should hold feats up to the level being gained" do
          built('Fighter')
          say('advance')
          levels = ChargenOptions.feat_rows(fresh, 'charclass', '', true).map { |row| feat(row.call[:name], 'prereq', 'level') }

          expect(levels.max).to eq 2
          expect(levels).to include 1
        end

        it "should count a repeatable feat's limit at the level being gained, as advance/info does" do
          built('Witch')
          gaining(14, [ 'Major Lesson' ])

          listed = ChargenOptions.feat_rows(fresh, 'charclass', 'Major Lesson', true).map { |row| row.call[:name] }
          expect(listed).to eq [ 'Major Lesson' ]

          allow(Pf2e).to receive(:can_take_feat_details?).and_return(true)
          expect(Pf2e.get_feat_options(fresh, 'charclass')).to include 'Major Lesson'
        end
      end

      describe "feats" do
        before(:each) do
          built('Fighter')
          score('Strength' => 16, 'Constitution' => 14, 'Dexterity' => 10)
        end

        it "should list only feats the pick takes, unless asked for the rest" do
          act('start_advancement')

          expect(every('feat:skill').map { |row| row[:available] }.uniq).to eq [ true ]
          unmet = every('feat:skill', 'all' => 'true').reject { |row| row[:available] }
          expect(unmet).to_not be_empty
          expect(unmet.map { |row| row[:reason] }).to all(be_present)
        end

        it "should find a feat by name" do
          act('start_advancement')

          expect(names(options('feat:charclass', 'filter' => 'intimidating strike'))).to eq [ 'Intimidating Strike' ]
        end

        it "should open a class feat on the class's own feats, and offer dedications beside them" do
          act('start_advancement')
          answer = options('feat:charclass')

          expect(answer[:group]).to eq 'class'
          expect(answer[:groups]).to eq [ { key: 'class', label: 'Fighter Feats' }, { key: 'dedication', label: 'Dedications' } ]
          expect(answer[:note]).to be_nil
          expect(every('feat:charclass').map { |row| feat(row[:name], 'assoc_charclass') }).to all(include('Fighter'))
        end

        it "should list every other class's dedication, with what an unmet one needs" do
          act('start_advancement')
          rows = every('feat:charclass', 'group' => 'dedication').to_h { |row| [ row[:name], row ] }

          expect(rows.size).to eq 15
          expect(rows).to_not have_key('Fighter Dedication')
          expect(rows['Barbarian Dedication']).to include(available: true, reason: nil)
          expect(rows['Ranger Dedication'][:available]).to be false
          expect(rows['Ranger Dedication'][:reason]).to include 'Dexterity'
        end

        it "should have no groups for another kind of feat" do
          act('start_advancement')

          expect(options('feat:skill')).to_not have_key(:groups)
        end

        it "should list a started archetype's feats in their own group" do
          gaining(4, [ 'Barbarian Dedication' ])
          answer = options('feat:charclass', 'group' => 'archetype:Barbarian Archetype')

          expect(answer[:groups].map { |group| group[:label] }).to eq [ 'Fighter Feats', 'Barbarian Archetype Feats', 'Dedications' ]
          expect(names(answer)).to include 'Basic Fury'
          expect(names(answer)).to_not include 'Barbarian Dedication'
          expect(open_pick('feat', 'charclass')[:hint])
            .to eq "You can spend your class feat on a fighter feat, a feat from an archetype you've entered, or a new dedication."
        end

        it "should list blocked dedications, none of them available, under one note" do
          gaining(6, [ 'Barbarian Dedication', 'Basic Fury' ])
          answer = options('feat:charclass', 'group' => 'dedication')
          rows = answer[:rows].to_h { |row| [ row[:name], row ] }

          expect(answer[:note]).to eq "You can't select another Dedication feat until you have two Barbarian Archetype feats besides Barbarian Dedication. You have one Barbarian Archetype feat: Basic Fury."
          expect(rows.size).to eq 14
          expect(rows.values.map { |row| row[:available] }.uniq).to eq [ false ]
          expect(rows).to_not have_key('Barbarian Dedication')
          expect(rows['Ranger Dedication'][:reason]).to include 'Dexterity'
          expect(rows.values.map { |row| row[:reason] }).to include(nil)
        end

        it "should refuse a group the character doesn't have" do
          act('start_advancement')

          expect(options('feat:charclass', 'group' => 'archetype:Barbarian Archetype')).to eq(error: t('pf2e.cg_web_no_such_list'))
        end
      end

      # Each list is asked of the rule that judges the pick, so a spell it lists is one the typed command takes, and
      # a spell it leaves out is one the command refuses.
      describe "spells" do
        def taken?(text)
          said = say(text)
          ok = said.grep(/\AFAILED/).empty?
          say('advance/undo') if ok
          ok
        end

        def sample(list, count = 8)
          (list.first(2) + list.last(2) + list.sample(count, :random => Random.new(4))).uniq
        end

        # Every spell written for the rank that the list leaves out, by the same rank rule the list uses.
        def left_out(listed, rank)
          Global.read_config('pf2e_spells').select do |_name, details|
            rank == 'cantrip' ? details['base_level'].to_i.zero? : details['base_level'].to_i == rank.to_i
          end.keys - listed
        end

        it "should list the spells advance/spell takes for a repertoire, and leave out the ones it refuses" do
          built('Sorcerer')
          act('start_advancement')
          entry = open_pick('repertoire')
          slot = entry[:open].first
          listed = every(slot[:element]).map { |row| row[:name] }

          expect(slot[:element]).to eq "spell:repertoire:Sorcerer:#{slot[:rank]}"
          expect(listed).to_not be_empty
          sample(listed).each { |spell| expect(taken?("advance/spell repertoire/#{slot[:rank]}=#{spell}")).to be(true), spell }
          sample(left_out(listed, slot[:rank])).each { |spell| expect(taken?("advance/spell repertoire/#{slot[:rank]}=#{spell}")).to be(false), spell }
        end

        it "should list the spells advance/spell takes for a spellbook's slots of any rank, each at its rank" do
          built('Wizard', 1, :option => 'Spell Substitution')
          act('start_advancement')
          slot = open_pick('spellbook')[:open].first
          rows = every(slot[:element])
          first = rows.select { |row| row[:rank] == '1' }.map { |row| row[:name] }

          expect(slot).to include(rank: 'any', element: 'spell:spellbook:Wizard:any', line: "Choose 2 spells of any rank up to 1st.")
          expect(first).to_not be_empty
          sample(rows).each { |row| expect(taken?("advance/spell spellbook/Wizard/#{row[:rank]}=#{row[:name]}")).to be(true), row[:name] }
          sample(left_out(first, '1')).each { |spell| expect(taken?("advance/spell spellbook/Wizard/1=#{spell}")).to be(false), spell }
        end

        it "should list the replacements for a spell the level chose once its rank is full, and replace it" do
          built('Sorcerer')
          act('start_advancement')
          slot = open_pick('repertoire')[:open].first
          chosen = every(slot[:element]).map { |row| row[:name] }.first(slot[:count])
          chosen.each { |spell| act('advance_spell', 'type' => 'repertoire', 'class' => 'Sorcerer', 'rank' => slot[:rank], 'spell' => spell) }

          old = chosen.first
          listed = every(slot[:element], 'replace' => old).map { |row| row[:name] }
          expect(listed).to_not be_empty
          expect(listed).to_not include(*chosen)

          made = act('advance_spell', 'type' => 'repertoire', 'class' => 'Sorcerer', 'rank' => slot[:rank], 'spell' => listed.first, 'old' => old)
          expect(made[:refused]).to be_nil
          expect(fresh.pf2_to_assign['repertoire'][slot[:rank]]).to include listed.first
          expect(fresh.pf2_to_assign['repertoire'][slot[:rank]]).to_not include old
        end

        it "should show a spell the level chose in Your Choices So Far with Replace, and take its replacement from there" do
          built('Sorcerer')
          act('start_advancement')
          slot = open_pick('repertoire')[:open].first
          spell = every(slot[:element]).first[:name]
          answer = act('advance_spell', 'type' => 'repertoire', 'class' => 'Sorcerer', 'rank' => slot[:rank], 'spell' => spell)

          spells = answer[:chosen].find { |one| one[:heading] == 'Spells' }
          list = spells[:lists].find { |one| one[:list] == 'repertoire:Sorcerer' }
          row = list[:spells].find { |one| one[:name] == spell }
          expect(list[:title]).to eq 'Your Repertoire'
          expect(row).to include(element: slot[:element], replace_heading: "Replace #{spell}")
          expect(spells[:rows].map { |one| one[:label] }).to_not include 'Repertoire'

          instead = every(row[:element], 'replace' => spell).first[:name]
          made = act('advance_spell', 'type' => 'repertoire', 'class' => 'Sorcerer', 'rank' => row[:rank], 'spell' => instead, 'old' => spell)
          names = made[:chosen].find { |one| one[:heading] == 'Spells' }[:lists].flat_map { |one| one[:spells].map { |found| found[:name] } }

          expect(made[:refused]).to be_nil
          expect(names).to include instead
          expect(names).to_not include spell
        end

        it "should find a spell by name" do
          built('Sorcerer')
          act('start_advancement')
          slot = open_pick('repertoire')[:open].first
          first = every(slot[:element]).first[:name]

          expect(names(options(slot[:element], 'filter' => first.downcase))).to include first
        end

        it "should offer the spells a signature can mark, each one the command takes" do
          built('Sorcerer', 2)
          act('start_advancement')
          entry = open_pick('signature')

          expect(entry[:hint]).to eq t('pf2e.advance_web_signature_line')
          entry[:open].each do |slot|
            expect(slot[:options]).to_not be_empty
            expect(slot[:label]).to eq t('pf2e.advance_web_signature_label', :rank => AdvanceMagicControls.rank_words(slot[:rank]))
            slot[:options].each { |spell| expect(taken?("advance/spell signature/#{slot[:rank]}=#{spell}")).to be(true), spell }
          end
        end

        it "should offer the swap's spells, and list the replacements advance/swapspell takes" do
          built('Sorcerer')
          answer = act('start_advancement')
          swap = answer[:swap]

          expect(swap).to include(heading: 'Swapping a Spell', line: t('pf2e.advance_web_swap_line'), label: 'Spell to swap out',
                                  replace_heading: 'Choose a Replacement')
          held = fresh.magic.repertoire['Sorcerer']
          expect(swap[:options].map { |one| one[:value] }).to match_array(held.values.flatten - AdvanceSpellPicks.locked_spells(fresh))

          offered = swap[:options].find { |one| one[:rank] != 'cantrip' } || swap[:options].first
          expect(offered[:element]).to eq "swap:#{offered[:rank]}"
          expect(offered[:label]).to eq AdvanceMagicControls.swap_option(offered[:value], offered[:rank])
          listed = every(offered[:element], 'replace' => offered[:value]).map { |row| row[:name] }

          expect(listed).to_not be_empty
          typed = lambda { |spell| "advance/swapspell repertoire/#{offered[:rank]}=#{offered[:value]}/#{spell}" }
          sample(listed, 4).each { |spell| expect(taken?(typed.call(spell))).to be(true), spell }
          sample(left_out(listed, offered[:rank]), 4).each { |spell| expect(taken?(typed.call(spell))).to be(false), spell }
        end

        it "should take the swap away once it's made, and back on Undo" do
          built('Sorcerer')
          answer = act('start_advancement')
          offered = answer[:swap][:options].first
          spell = every(offered[:element], 'replace' => offered[:value]).first[:name]

          made = act('swap_spell', 'type' => 'repertoire', 'rank' => offered[:rank], 'old' => offered[:value], 'new' => spell)
          expect(made[:refused]).to be_nil
          expect(made[:swap]).to be_nil
          expect(made[:notices]).to eq [ "You swapped #{offered[:value]} for #{spell} in your repertoire." ]
          expect(made[:undo][:note]).to include "swapped #{offered[:value]} for #{spell} in your repertoire"
          expect(undo[:swap]).to_not be_nil
        end

        it "should not offer or take a swap for a spell the level already added" do
          built('Sorcerer')
          act('start_advancement')
          slot = open_pick('repertoire')[:open].first
          added = every(slot[:element]).first[:name]
          act('advance_spell', 'type' => 'repertoire', 'class' => 'Sorcerer', 'rank' => slot[:rank], 'spell' => added)
          offered = view[:swap][:options].find { |one| one[:rank] == slot[:rank] }

          expect(every(offered[:element], 'replace' => offered[:value]).map { |row| row[:name] }).to_not include added
          expect(say("advance/swapspell repertoire/#{slot[:rank]}=#{offered[:value]}/#{added}").last)
            .to eq "FAILED: #{t('pf2e.already_has', :item => 'spell')}"
        end

        it "should not take a spell the level's swap already brought in" do
          built('Sorcerer')
          act('start_advancement')
          offered = view[:swap][:options].find { |one| one[:rank] == '1' }
          brought = every(offered[:element], 'replace' => offered[:value]).first[:name]
          act('swap_spell', 'type' => 'repertoire', 'rank' => '1', 'old' => offered[:value], 'new' => brought)

          expect(say("advance/spell repertoire/1=#{brought}").grep(/\AFAILED/)).to_not be_empty
          expect(every(open_pick('repertoire')[:open].first[:element]).map { |row| row[:name] }).to_not include brought
        end

        it "should offer no swap to a prepared caster" do
          built('Wizard', 1, :option => 'Spell Substitution')

          expect(act('start_advancement')[:swap]).to be_nil
        end

        it "should refuse a spell list outside a level, or one the level doesn't give" do
          built('Sorcerer')

          expect(options('spell:repertoire:Sorcerer:1')).to eq(error: t('pf2e.cg_web_no_such_list'))
          act('start_advancement')
          [ 'spell:spellbook:Sorcerer:1', 'spell:repertoire:Sorcerer:9', 'spell:repertoire:Wizard:1', 'swap:9', 'swap:1' ].each do |element|
            expect(options(element)).to eq({ error: t('pf2e.cg_web_no_such_list') }), element
          end
        end
      end

      describe "a list that isn't open" do
        before(:each) { built('Fighter') }

        it "should refuse every list outside a level" do
          expect(options('feat:charclass')).to eq(error: t('pf2e.cg_web_no_such_list'))
        end

        it "should refuse a slot the level doesn't give, or one already filled" do
          act('start_advancement')
          act('select_advance_feat', 'type' => 'charclass', 'feat' => 'Intimidating Strike')

          [ 'feat:ancestry', 'feat:charclass', 'feat:dedication', 'choice:Nothing', 'retrain', 'spell:repertoire:1', '' ].each do |element|
            expect(options(element)).to eq({ error: t('pf2e.cg_web_no_such_list') }), element
          end
        end

        it "should refuse anyone but the character" do
          expect(request(PF2AdvanceOptionsHandler, { 'element' => 'feat:skill' }, :viewer => make("Other"))).to eq(error: t('dispatcher.not_allowed'))
        end
      end

      it "should list the feats a retrain takes, and no others" do
        built('Fighter')
        taking = { 'feat' => 'Sudden Charge', 'from' => 'Sudden Charge', 'bucket' => 'charclass', 'level' => 1, 'to' => nil }
        fresh.update(:advancing => true, :pf2_to_assign => {}, :pf2_advancement => { 'retrains' => [ taking ] },
                     :pf2_feats => fresh.pf2_feats.merge('charclass' => [ 'Sudden Charge' ]))

        expect(every('retrain').map { |row| row[:name] }).to eq Retrain.options(fresh, taking)
        expect(every('retrain')).to_not be_empty
        expect(open_pick('retrain')).to include(element: 'retrain', action: 'retrain_feat')
      end
    end
  end
end
