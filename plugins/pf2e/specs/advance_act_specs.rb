require "plugin_test_loader"
require_relative "support/auto_builder"
require_relative "support/advance_web_driver"

module AresMUSH
  module Pf2e

    # A level gained on the portal: `pf2AdvanceAct`, `pf2AdvanceUndo`, and `pf2AdvanceRedo`. A level finished on the
    # tab leaves the same sheet as the same picks typed, every refusal leaves the level as it was, and a page that
    # shows an older level changes nothing.
    describe "gaining a level on the portal", :dbtest => true do
      include AdvanceWebDriver

      OUT_OF_DATE = "Your choices for this level changed after this page loaded, so nothing was saved just now. This page now shows your choices as they stand. Check them, then try again.".freeze
      UNDO_STALE = "Your advancement choices changed in a way that Undo can't change. To edit an earlier choice, reset level advancement.".freeze
      NOT_IN_LEVEL = "Your character isn't in level advancement right now.".freeze
      STRIKE = { 'type' => 'charclass', 'feat' => 'Intimidating Strike' }.freeze

      before(:each) { set_up_web }
      after(:each) { @chars.each(&:delete) }

      def plain(text)
        ChargenView.plain(text)
      end

      def draft
        char = fresh
        [ char.advancing, char.pf2_to_assign, char.pf2_advancement ]
      end

      # What a finished character holds, for comparing two of them.
      def sheet(char)
        char = fresh(char)

        { level: char.pf2_level, xp: char.pf2_xp, advancing: char.advancing ? true : false, to_assign: char.pf2_to_assign, draft: char.pf2_advancement,
          feats: char.pf2_feats, features: char.pf2_features, languages: char.pf2_lang.sort, tracker: char.pf2_level_tracker,
          skills: char.skills.to_a.to_h { |one| [ one.name, one.prof_level ] }.reject { |_name, rank| rank == 'untrained' },
          scores: char.abilities.to_a.to_h { |one| [ one.name, one.base_val ] }, saves: char.combat.saves,
          weapons: char.combat.weapon_prof, groups: char.combat.weapon_group_prof, perception: char.combat.perception,
          hp: Pf2eHP.get_max_hp(char), archetypes: char.pf2_archetypeinfo, faith: char.pf2_faith,
          familiar: Familiar.record(char).except('job'),
          magic: char.magic && %w(repertoire spellbook signature_spells innate_spells tradition spell_abil spells_per_day)
                                 .to_h { |name| [ name, char.magic.send(name) ] } }
      end

      # The familiar's details the tab sets, one at a time.
      FAMILIAR = { 'name' => 'Smudge', 'species' => 'cat', 'form' => 'land' }.freeze

      # The pick the tab would make for an open entry, taking the first thing it offers, unless `@forced` names
        # the pick for its kind.
      def first_pick(entry)
        forced = (@forced || {})[entry[:kind]]
        return forced.call(entry) if forced

        case entry[:kind]
        when 'raise_ability' then [ 'advance_raise', { 'type' => 'attributes', 'value' => 'Strength, Dexterity, Intelligence, Wisdom' } ]
        when 'raise_skill', 'raise_skill_choice'
          [ 'advance_raise', { 'type' => entry[:type], 'slot' => entry[:slot], 'value' => entry[:candidates].first['name'] }.compact ]
        when 'language' then [ 'advance_language', { 'language' => entry[:groups].first[:options].first } ]
        when 'feat' then [ 'select_advance_feat', { 'type' => entry[:type], 'feat' => options(entry[:element])[:rows].first[:name] } ]
        when 'class_option' then [ 'advance_option', { 'feature' => entry[:feature], 'value' => entry[:options].first } ]
        when 'feat_choice'
          rows = entry[:rows] || options(entry[:element])[:rows]
          [ 'choose_option', { 'option' => entry[:choice], 'value' => rows.first[:name] } ]
        when 'repertoire', 'spellbook', 'innate'
          slot = entry[:open].first
          row = options(slot[:element])[:rows].first
          [ 'advance_spell', { 'type' => entry[:type], 'class' => entry[:class], 'rank' => row[:rank] || slot[:rank], 'spell' => row[:name] }.compact ]
        when 'signature'
          slot = entry[:open].first
          [ 'advance_spell', { 'type' => 'signature', 'class' => entry[:class], 'rank' => slot[:rank], 'spell' => slot[:options].first }.compact ]
        when *AdvanceControls::ARCHETYPE_TYPES.keys then [ 'advance_archetype', { 'type' => entry[:type], 'value' => entry[:options].first } ]
        when 'familiar'
          field = entry[:fields].find { |one| one[:value].nil? }
          [ 'set_familiar_detail', { 'field' => field[:field], 'value' => FAMILIAR[field[:field]] } ]
        end
      end

      def typed(action, args)
        case action
        when 'advance_raise' then "advance/raise #{args['type']}=#{args['value']}"
        when 'advance_language' then "advance/language #{args['language']}"
        when 'select_advance_feat' then "advance/feat #{args['type']}=#{args['feat']}"
        when 'advance_option' then "advance/option #{args['feature']}=#{args['value']}"
        when 'choose_option' then "advance/option #{args['option']}=#{args['value']}"
        when 'advance_spell' then "advance/spell #{[ args['type'], args['class'], args['rank'] ].compact.join('/')}=#{args['spell']}"
        when 'swap_spell' then "advance/swapspell repertoire/#{args['rank']}=#{args['old']}/#{args['new']}"
        when 'advance_archetype' then "advance/archetype #{args['type']}=#{args['value']}"
        when 'set_familiar_detail' then "familiar/#{args['field']} #{args['value']}"
        end
      end

      # Spends the level's class feat on the named feat; the other feat slots take the first feat offered.
      def class_feat(name)
        @forced = { 'feat' => lambda { |entry|
          feat = entry[:type] == 'charclass' ? name : options(entry[:element])[:rows].first[:name]
          [ 'select_advance_feat', { 'type' => entry[:type], 'feat' => feat } ]
        } }
      end

      # The optional spell swap, as the tab offers it: the first spell to swap out, and the first replacement.
      def swap_pick(answer)
        offered = answer[:swap][:options].first
        row = options(offered[:element], 'replace' => offered[:value])[:rows].first

        [ 'swap_spell', { 'type' => 'repertoire', 'rank' => offered[:rank], 'old' => offered[:value], 'new' => row[:name] } ]
      end

      # Takes the character through a whole level on the tab, then another like it through the same picks typed.
      #
      # `setup` runs on each character before the level, and `extra` answers picks the tab makes once nothing is
      # left, such as the optional swap.
      def level_both_ways(charclass, from, option: nil, setup: nil, extra: nil)
        other = built(charclass, from, :option => option)
        setup&.call
        built(charclass, from, :option => option)
        setup&.call
        expect(sheet(@char)).to eq sheet(other)

        picks = []
        answer = act('start_advancement')

        30.times do
          entry = answer[:open].first
          break unless entry

          picks << first_pick(entry)
          answer = act(*picks.last)
          expect(answer[:refused]).to be_nil, "#{picks.last}: #{answer[:refused]}"
        end

        Array(extra&.call(answer)).each do |pick|
          picks << pick
          answer = act(*pick)
          expect(answer[:refused]).to be_nil, "#{pick}: #{answer[:refused]}"
        end

        expect(answer[:finish][:ready]).to be true
        done = act('finish_advancement')
        expect(done[:refused]).to be_nil

        [ 'advance', *picks.map { |pick| typed(*pick) }, 'advance/done' ].each do |text|
          expect(say(text, :char => other).grep(/\AFAILED/)).to eq([]), text
        end

        expect(sheet(@char)).to eq sheet(other)
        expect(fresh.pf2_level).to eq from + 1

        [ picks, done ]
      end

      describe "a whole level" do
        it "should leave the sheet the typed commands leave at level 2" do
          picks, done = level_both_ways('Fighter', 1)

          expect(picks.map(&:first)).to include 'select_advance_feat'
          expect(done[:notices].first).to eq "Success! Your character is now level 2. To see the updated sheet, open the Sheet tab."
          expect(done[:state]).to eq 'ready'
          expect(done[:level]).to eq 3
        end

        it "should leave the sheet the typed commands leave at level 5, with boosts, skills, a language, and a class option" do
          picks, = level_both_ways('Fighter', 4)

          expect(picks.map(&:first)).to include 'advance_raise', 'advance_language', 'select_advance_feat', 'advance_option'
          expect(picks.count { |action, _args| action == 'advance_raise' }).to be >= 2
        end
      end

      describe "a whole level of magic, archetypes, and a familiar" do
        it "should match the typed commands for a spontaneous caster who swaps a spell" do
          picks, = level_both_ways('Sorcerer', 1, :extra => lambda { |answer| [ swap_pick(answer) ] })
          _action, swap = picks.find { |action, _args| action == 'swap_spell' }

          expect(picks.map(&:first)).to include 'advance_spell'
          expect(fresh.magic.repertoire['Sorcerer'][swap['rank']]).to include swap['new']
          expect(fresh.magic.repertoire['Sorcerer'][swap['rank']]).to_not include swap['old']
        end

        it "should match the typed commands for a spontaneous caster's signature spells" do
          picks, = level_both_ways('Sorcerer', 2)

          expect(picks.select { |action, args| action == 'advance_spell' && args['type'] == 'signature' }.size).to eq 2
        end

        it "should match the typed commands for a prepared caster" do
          picks, = level_both_ways('Wizard', 1, :option => 'Spell Substitution')

          expect(picks.count { |action, args| action == 'advance_spell' && args['type'] == 'spellbook' }).to eq 2
        end

        it "should match the typed commands for an archetype's dedication and its specialty" do
          class_feat('Barbarian Dedication')
          picks, = level_both_ways('Fighter', 1, :setup => lambda { score('Strength' => 16, 'Constitution' => 14) })

          types = picks.select { |action, _args| action == 'advance_archetype' }.map { |_action, args| args['type'] }
          expect(types).to eq %w(specialty specialtychoice)
        end

        it "should match the typed commands for a dedication with a deity, a sanctification, and a key attribute" do
          class_feat('Cleric Dedication')
          setup = lambda do
            score('Wisdom' => 14)
            fresh.update(:pf2_faith => fresh.pf2_faith.merge('alignment' => 'OL'))
          end
          picks, = level_both_ways('Fighter', 1, :setup => setup)

          types = picks.select { |action, _args| action == 'advance_archetype' }.map { |_action, args| args['type'] }
          expect(types).to include 'deity', 'sanctification'
        end

        it "should match the typed commands for a level that gives a familiar" do
          class_feat('Familiar')
          picks, = level_both_ways('Wizard', 1, :option => 'Spell Substitution')

          expect(picks.select { |action, _args| action == 'set_familiar_detail' }.map { |_action, args| args['field'] }).to eq %w(name species form)
          expect(Familiar.job(fresh)).to_not be_nil
          expect(Familiar.details(fresh).slice('name', 'species', 'form')).to eq FAMILIAR
        end
      end

      describe "what the level's feats give" do
        def feat_gains
          found = view[:chosen].find { |group| group[:heading] == 'When You Finish This Level' }
          found[:tables].find { |table| table[:caption] == 'From Your Feats' }[:rows]
        end

        it "should say the ranks a lore reaches, which finishing the level gives it" do
          built('Fighter', 3)
          act('start_advancement')
          act('select_advance_feat', 'type' => 'skill', 'feat' => 'Additional Lore')
          act('choose_option', 'option' => 'Additional Lore', 'value' => 'Theater Lore')

          expect(feat_gains).to eq [ { label: 'Additional Lore',
                                       text: "You become trained in Theater Lore. Additional Lore's 3rd-level increase then makes you an expert." } ]

          10.times do
            entry = view[:open].first
            entry ? act(*first_pick(entry)) : break
          end
          expect(act('finish_advancement')[:refused]).to be_nil
          expect(Pf2eSkills.get_skill_prof(fresh, 'Theater Lore')).to eq 'expert'

          # The same feat's next increase, when the level it's due at starts.
          fresh.update(:pf2_level => 6)
          act('start_advancement')
          expect(feat_gains).to eq [ { label: 'Additional Lore', text: "Additional Lore's 7th-level increase makes you a master in Theater Lore." } ]
        end
      end

      describe "a pick at a time" do
        before(:each) do
          built('Fighter')
          score('Strength' => 16, 'Constitution' => 14)
        end

        it "should offer to start the level, and start it" do
          ready = view

          expect(ready[:start]).to eq(line: "Starting level advancement doesn't change your sheet. Make each choice here or in a MUSH client, and your sheet will change only when you finish level advancement. You can Undo any choice, or reset advancement and start again.")
          expect(ready[:open]).to be_nil

          answer = act('start_advancement')

          expect(answer[:state]).to eq 'advancing'
          expect(answer[:chosen]).to eq []
          expect(answer[:chosen_line]).to eq "You haven't made any choices for this level yet."
          expect(answer[:notices]).to eq []
          expect(fresh.advancing).to be true
        end

        it "should show each open pick with its control" do
          answer = act('start_advancement')

          expect(answer[:open].map { |one| [ one[:kind], one[:type] ] }).to eq [ %w(feat charclass), %w(feat skill) ]
          expect(open_pick('feat', 'charclass', :from => answer))
            .to include(action: 'select_advance_feat', element: 'feat:charclass', label: 'Class', heading: 'Choose a Class Feat', count: 1, in_game: false,
                        line: "Choose your class feat.", hint: "You can spend your class feat on a fighter feat or a dedication.")
          expect(answer[:open].map { |one| one[:line] }).to eq answer[:left]
          expect(answer[:in_game]).to be_nil
          expect(answer[:words]).to eq(search: "Search by a feat's name or trait", show_all: "Also show feats I can't select yet",
                                       card_hint: "Select a feat's name to read about it.", none_match: "No feats match your search.",
                                       choice_search: "Search by name", skill_search: "Search for a skill or lore",
                                       language_choose: "Choose a language", not_chosen: "Not chosen yet")
          expect(answer[:spell_words]).to eq(search: "Search by a spell's name or trait", none_match: "No spells match your search.",
                                             card_hint: "Select a spell's name to read about it.", no_spells: "You haven't chosen any spells yet.")
          expect(answer[:finish]).to include(ready: false, line: "You can finish level advancement once you've made every choice.")
        end

        it "should say what a pick did, and offer it to Undo" do
          act('start_advancement')
          answer = act('select_advance_feat', STRIKE)

          expect(answer[:chosen_line]).to be_nil
          expect(answer[:notices]).to eq [ "You selected Intimidating Strike as your class feat." ]
          expect(answer[:undo]).to eq(can_undo: true, can_redo: false,
                                      note: "Undo takes back your last change, which selected Intimidating Strike as your class feat.")
        end

        it "should offer an archetype's picks, and not be ready to finish until they're made" do
          act('start_advancement')
          answer = act('select_advance_feat', 'type' => 'charclass', 'feat' => 'Barbarian Dedication')

          expect(open_pick('archetype_specialty', :from => answer))
            .to eq(kind: 'archetype_specialty', line: "Choose your archetype specialty.", in_game: false, action: 'advance_archetype',
                   type: 'specialty', heading: 'Your Archetype', options: %w(Animal Dragon Fury Giant Spirit Superstition), blocked: nil)
          expect(answer[:in_game]).to be_nil
          expect(answer[:finish][:ready]).to be false

          answer = act('advance_archetype', 'type' => 'specialty', 'value' => 'Fury')
          expect(answer[:refused]).to be_nil
          expect(open_pick('archetype_specialty', :from => answer)).to be_nil
        end

        it "should take picks back and put them back" do
          act('start_advancement')
          before = draft
          act('select_advance_feat', STRIKE)
          after = draft

          answer = undo
          expect(answer[:notices]).to eq [ "Taken back: selected Intimidating Strike as your class feat." ]
          expect(answer[:undo]).to include(can_undo: false, can_redo: true)
          expect(draft).to eq before

          expect(redo_step[:notices]).to eq [ "Put back: selected Intimidating Strike as your class feat." ]
          expect(draft).to eq after
        end

        it "should reset the level and leave nothing to take back" do
          before = sheet(@char)
          act('start_advancement')
          act('select_advance_feat', STRIKE)
          expect(view[:reset]).to eq(question: "Reset your advancement to level 2?", confirm: "Reset Level 2", cancel: "Keep My Choices",
                                     warning: "Resetting will clear every choice you've made in advancement. Your sheet will stay as it was before you started level advancement, and you can start level advancement whenever you like.")

          answer = act('reset_advancement')

          expect(answer[:state]).to eq 'ready'
          expect(answer[:notices]).to eq [ "You've reset your advancement to level 2. Your sheet is as it was before you started the level." ]
          # Chargen's filled slots stay in `pf2_to_assign` until a level takes their place, so they go with it.
          expect(sheet(@char)).to eq before.merge(to_assign: {})
          expect(DraftJournal.rows(fresh)).to eq []
        end

        it "should ask before finishing" do
          act('start_advancement')

          expect(view[:finish]).to include(question: "Finish advancing to level 2?", confirm: "Finish Advancing to Level 2", cancel: "Go Back",
                                           warning: "Your sheet will change with your choices, and 1,000 XP will be deducted from your XP total. After you select Finish Advancing to Level 2, only staff can change your choices made in this level advancement.")
        end

        it "should say when an Intelligence boost opens a skill and a language" do
          score('Intelligence' => 10)
          act('start_advancement')
          fresh.update(:pf2_to_assign => { 'raise ability' => Array.new(4, 'open') })

          answer = act('advance_raise', 'type' => 'attributes', 'value' => 'Strength, Dexterity, Constitution, Intelligence')

          expect(answer[:notices]).to eq [ "You chose Strength, Dexterity, Constitution, and Intelligence for your attribute boosts.",
                                           "Your Intelligence modifier went up, so you also choose a skill to become trained in and a language to learn." ]
          expect(answer[:open].map { |one| one[:kind] }).to eq %w(raise_skill language)
          expect(answer[:left]).to eq [ "Choose an untrained skill to become trained in.", "Choose your remaining languages." ]
        end

        it "should list a skill increase beside the untrained skill an Intelligence boost opens" do
          act('start_advancement')
          fresh.update(:pf2_to_assign => { 'raise skill' => [ 'open', 'open untrained' ] })

          expect(view[:left]).to eq [ "Choose your skill increase.", "Choose an untrained skill to become trained in." ]
          expect(view[:open].map { |one| one.slice(:kind, :slot, :count, :line) })
            .to eq [ { kind: 'raise_skill', slot: 'free', count: 1, line: view[:left].first },
                     { kind: 'raise_skill', slot: 'untrained', count: 1, line: view[:left].last } ]
          expect(Pf2e.advancement_messages(fresh).join).to include(t('pf2e.adv_item_raise', :item => 'skill'), t('pf2e.adv_item_raise_untrained_skill'))
        end

        it "should leave the other skill pick open, whichever one is made first" do
          act('start_advancement')
          fresh.update(:pf2_to_assign => { 'raise skill' => [ 'open', 'open untrained' ] })
          skill = view[:open].last[:candidates].first['name']

          answer = act('advance_raise', 'type' => 'skill', 'slot' => 'free', 'value' => skill)

          expect(answer[:open].map { |one| one[:slot] }).to eq [ 'untrained' ]
          expect(answer[:open].first[:candidates].map { |one| one['name'] }).not_to include(skill)
        end
      end

      describe "what finishing says after the level" do
        def said(state)
          AdvanceWeb.notices('finish_advancement', {}, Ok.new(:state => { 'level' => 2 }.merge(state))).drop(1)
        end

        it "should give a companion's line and the gear it can't wear any more" do
          expect(said('companion' => 'Ash is now a mature companion.', 'gear' => [ { 'name' => 'Ash', 'item' => 'barding' } ]))
            .to eq [ 'Ash is now a mature companion.', "Ash can no longer wear your barding, so it's back in your inventory." ]
        end

        it "should name a request the level opened, with no command" do
          expect(said('familiar_request' => 12)).to eq [ "Staff need to approve your familiar. Your approval request (request #12) is awaiting staff review." ]
          expect(said('familiar_request' => 12, 'patron' => 'http://wiki/patron'))
            .to eq [ "Staff need to approve your familiar and your patron. Use the Patron Template at http://wiki/patron to describe your patron in your approval request (request #12)." ]
          expect(said('companion_request' => 13, 'companion_named' => false))
            .to eq [ "Staff need to approve your animal companion's name, so set the name for your animal companion in a MUSH client. Your approval request (request #13) is awaiting staff review." ]
          expect(said('companion_request' => 13, 'companion_named' => true)).to eq [ plain(t('pf2e.companion_request_opened', :number => 13)) ]
        end
      end

      it "should tell the player what to send staff for a feat staff add by hand" do
        built('Fighter')
        said = AdvanceWeb.notices('select_advance_feat', { 'type' => 'charclass' }, Ok.new(:state => { 'feat' => 'Verdant Weapon', 'type' => 'charclass' }))

        expect(said.last).to start_with "Staff must add Verdant Weapon to your sheet by hand. Send a request that says which weapon is your verdant weapon"
      end

      describe "refusals" do
        before(:each) { built('Fighter') }

        # A refused request answers the view as it stands and changes nothing.
        def refused(answer, before)
          expect(draft).to eq before
          expect(answer[:notices]).to be_nil
          expect(answer[:state]).to be_present
          answer[:refused]
        end

        it "should refuse anyone but the character, staff included" do
          admin = make("Admin")
          allow_any_instance_of(Character).to receive(:is_admin?) { |one| one.id == admin.id }

          [ make("Other"), admin ].each do |viewer|
            expect(act('start_advancement', {}, :viewer => viewer)).to eq(error: t('dispatcher.not_allowed'))
            [ PF2AdvanceUndoHandler, PF2AdvanceRedoHandler ].each do |handler|
              expect(request(handler, {}, :viewer => viewer)).to eq(error: t('dispatcher.not_allowed'))
            end
          end

          expect(fresh.advancing).to be_falsey
        end

        it "should refuse an action outside the tab's list" do
          [ 'select_feat', 'learn_spell', 'commit_stage', 'restore_stage', 'set_base_info', 'nonsense', '' ].each do |name|
            expect(act(name)).to eq({ error: t('pf2e.unknown_action', :action => name) }), name
          end
        end

        it "should refuse a start in an encounter, or with a familiar awaiting approval" do
          stamp = view[:stamp]
          before = draft

          allow(PF2Encounter).to receive(:in_active_encounter?).and_return(true)
          expect(refused(act('start_advancement', {}, :stamp => stamp), before))
            .to start_with "You can't advance to level 2 while your character is in an active encounter."

          allow(PF2Encounter).to receive(:in_active_encounter?).and_return(false)
          allow(Familiar).to receive(:awaiting_approval?).and_return(true)
          expect(refused(act('start_advancement', {}, :stamp => stamp), before)).to start_with "Your familiar is awaiting staff approval"
        end

        it "should refuse a second start" do
          act('start_advancement')

          expect(refused(act('start_advancement'), draft)).to eq "You've already started level advancement."
        end

        it "should refuse every pick, Undo, and Redo outside a level" do
          before = draft

          (ChargenStep::ADVANCE_WEB - [ 'start_advancement' ]).each { |name| expect(refused(act(name), before)).to eq(NOT_IN_LEVEL), name }
          expect(refused(undo, before)).to eq NOT_IN_LEVEL
          expect(refused(redo_step, before)).to eq NOT_IN_LEVEL
        end

        it "should refuse to finish with a choice left" do
          act('start_advancement')

          expect(refused(act('finish_advancement'), draft)).to eq "You still have choices to make before you can finish advancing to level 2."
          expect(fresh.pf2_level).to eq 1
        end

        it "should refuse a feat the character doesn't qualify for, and one that doesn't fit the slot" do
          act('start_advancement')
          before = draft

          expect(refused(act('select_advance_feat', 'type' => 'charclass', 'feat' => 'Fighter Dedication'), before)).to eq plain(t('pf2e.does_not_qualify'))
          expect(refused(act('select_advance_feat', 'type' => 'charclass', 'feat' => 'Toughness'), before))
            .to eq plain(t('pf2e.bad_feat_type', :type => 'charclass', :keys => 'general'))
        end

        it "should refuse anything the level doesn't give" do
          act('start_advancement')
          before = draft

          [ [ 'advance_raise', { 'type' => 'skill', 'value' => 'Athletics' } ], [ 'advance_language', { 'language' => 'Kamin' } ],
            [ 'advance_option', { 'feature' => 'Fighter Weapon Mastery', 'value' => 'Axe' } ], [ 'choose_option', { 'option' => 'Nothing', 'value' => 'x' } ],
            [ 'retrain_feat', { 'feat' => 'Toughness' } ], [ 'advance_raise', {} ], [ 'select_advance_feat', {} ] ].each do |action, args|
            expect(refused(act(action, args), before)).to be_present, action
          end
        end

        it "should refuse when there's nothing to undo or redo" do
          act('start_advancement')

          expect(refused(undo, draft)).to eq "There is nothing left to take back."
          expect(refused(redo_step, draft)).to eq "There is nothing to put back."
        end

        it "should refuse to undo past a change no step recorded" do
          act('start_advancement')
          act('select_advance_feat', STRIKE)
          fresh.update(:pf2_traits => Array(fresh.pf2_traits) + [ 'spec' ])

          expect(view[:undo]).to eq(can_undo: false, can_redo: false, note: UNDO_STALE)
          expect(refused(undo, draft)).to eq UNDO_STALE
        end
      end

      describe "a page that loaded before the level changed in the game" do
        before(:each) do
          built('Fighter')
          act('start_advancement')
        end

        it "should refuse every request from it, and show the level as it stands" do
          old = view[:stamp]
          say('advance/feat charclass=Intimidating Strike')
          before = draft

          ChargenStep::ADVANCE_WEB.each { |name| expect(act(name, {}, :stamp => old)[:refused]).to eq(OUT_OF_DATE), name }
          expect(redo_step(:stamp => old)[:refused]).to eq OUT_OF_DATE
          answer = undo(:stamp => old)

          expect(answer[:refused]).to eq OUT_OF_DATE
          expect(answer[:chosen].first[:rows].first[:items].first[:name]).to eq 'Intimidating Strike'
          expect(draft).to eq before
        end

        it "should refuse a request with no stamp" do
          expect(act('reset_advancement', {}, :stamp => nil)[:refused]).to eq OUT_OF_DATE
          expect(fresh.advancing).to be true
        end

        it "should not let it replace a skill increase made in the game" do
          fresh.update(:pf2_to_assign => { 'raise skill' => [ 'open' ] })
          old = view[:stamp]
          said = say('advance/raise skill=Stealth')
          expect(fresh.pf2_to_assign['raise skill']).to eq([ 'Stealth' ]), said.inspect

          expect(act('advance_raise', { 'type' => 'skill', 'value' => 'Arcana' }, :stamp => old)[:refused]).to eq OUT_OF_DATE
          expect(fresh.pf2_to_assign['raise skill']).to eq [ 'Stealth' ]
        end

        it "should keep the same stamp when only the XP changed" do
          old = view[:stamp]
          Pf2e.award_xp(fresh, 100, 'spec', 'a scene')

          expect(view[:stamp]).to eq old
        end
      end
    end
  end
end
