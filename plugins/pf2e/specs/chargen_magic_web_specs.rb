require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Step 4's spells, familiar, and companion's name on the portal's tab: the spell lists `pf2ChargenOptions`
    # offers, the controls the view sends, and the picks through `pf2ChargenAct`. A witch built on the tab from step
    # 1 to Done, and an animal-order druid finished on it, end up with the same sheets as characters given the same
    # choices through the commands.
    describe "chargen magic on the portal", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)
        allow(Website).to receive(:check_login).and_return(nil)
        allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(false)

        @chars = []
        @typed = []
      end

      after(:each) { @chars.each(&:delete) }

      def start(name)
        char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << char
        char.update(:chargen_stage => 4)
        Pf2eAbilities.factory_default(char)
        Pf2eSkills.factory_default(char)
        Character[char.id]
      end

      def reread(char = @char)
        Character[char.id]
      end

      # A level 1 character of the class at step 4, built through the commands, every pick there still open.
      def to_feats(charclass, name: charclass, **options)
        @char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << @char
        builder = AutoBuilder.new(@char)
        builder.build_level_one(charclass, stop_at_feats: true, **options)
        expect(builder.failures).to eq []
        @char = reread
      end

      def request(args, viewer = nil)
        double(:args => { 'id' => @char.id }.merge(args), :enactor => viewer || reread)
      end

      # A pick from the tab, kept with the command that makes the same pick in the game.
      def act(action, args = {}, typed = nil)
        @typed << typed if typed
        PF2ChargenActHandler.new.handle(request({ 'action' => action, 'args' => args }))
      end

      def act!(action, args, typed)
        answer = act(action, args, typed)
        expect(answer[:refused]).to be_nil, "#{action} #{args.inspect}: #{answer[:refused]}"
        answer
      end

      def state
        PF2ChargenStateHandler.new.handle(request({}))
      end

      def controls
        state[:controls]
      end

      def options(element, filter: '', page: 1, replace: nil)
        args = { 'element' => element, 'filter' => filter, 'page' => page.to_s }
        args['replace'] = replace if replace
        PF2ChargenOptionsHandler.new.handle(request(args))
      end

      def every_row(element, filter: '', replace: nil)
        rows = []
        (1..100).each do |page|
          answer = options(element, filter: filter, page: page, replace: replace)
          raise answer[:error] if answer[:error]

          rows.concat(answer[:rows])
          return rows unless answer[:more]
        end
        raise "#{element} never ran out of pages"
      end

      def names(rows)
        rows.map { |row| row[:name] }
      end

      def known_spells(charclass, char = reread)
        held = Pf2emagic::Entries.known(char.magic, charclass)
        (held.is_a?(Hash) ? held.values.flatten : Array(held)).map(&:to_s)
      end

      def typed_rank(rank)
        rank.to_s == 'cantrip' ? '0' : rank.to_s
      end

      # ------------------------------------------------------------------------------
      # Filling step 4 from what the tab offers
      # ------------------------------------------------------------------------------

      # Makes the first open pick step 4's controls offer, or answers false when none is left.
      def next_pick(names_for)
        c = controls
        return false unless c

        slot = c[:slots].find { |kind| kind[:open].to_i.positive? }
        if c[:featskills]
          skill = c[:featskills][:candidates].first
          return act!('train_skill', { 'type' => 'free', 'skill' => skill }, "skill/set free=#{skill}") unless c[:featskills][:ready]

          return act!('commit_stage', { 'stage' => 'featskills' }, 'commit featskills')
        end
        if slot
          feat = every_row(slot[:element]).find { |row| row[:available] && row[:reopens].empty? } || every_row(slot[:element]).first
          return act!('select_feat', { 'type' => slot[:type], 'feat' => feat[:name] }, "cg/feat #{slot[:type]}=#{feat[:name]}")
        end

        choice = c[:choices].find { |found| found[:left].to_i.positive? }
        if choice
          value = (choice[:rows] || every_row(choice[:element])).find { |row| row[:available] }[:name]
          return act!('choose_option', { 'option' => choice[:name], 'value' => value }, "cg/option #{choice[:name]}=#{value}")
        end

        spells = c[:spells] || {}
        (spells[:lists] || []).each do |list|
          open = list[:open].first
          next unless open

          spell = every_row(open[:element]).first[:name]
          return act!('learn_spell', { 'class' => list[:class], 'rank' => open[:rank], 'spell' => spell },
                      "addspell #{list[:class]}/#{typed_rank(open[:rank])} = #{spell}")
        end

        innate = spells[:innate] && spells[:innate][:open].first
        if innate
          spell = every_row(innate[:element]).first[:name]
          return act!('learn_innate_spell', { 'rank' => innate[:rank], 'spell' => spell }, "addspell innate/#{typed_rank(innate[:rank])} = #{spell}")
        end

        familiar = c[:familiar]
        field = familiar && familiar[:fields].find { |one| one[:value].blank? }
        if field
          value = field[:options] ? field[:options].first[:value] : names_for.fetch(field[:field])
          return act!('set_familiar_detail', { 'field' => field[:field], 'value' => value }, "familiar/#{field[:field]} #{value}")
        end

        name = c[:companion] && c[:companion][:name]
        if name && name[:value].blank?
          return act!('name_companion', { 'name' => names_for.fetch('companion') }, "companion/name #{names_for.fetch('companion')}")
        end

        false
      end

      def finish_feats(names_for)
        40.times { return unless next_pick(names_for) }
        raise "step 4 never finished"
      end

      # What the finished sheet holds that step 4 sets, in one shape for both characters.
      def sheet(char)
        char = reread(char)
        magic = char.magic

        { 'to_assign' => char.pf2_to_assign, 'checkpoint' => char.pf2_checkpoint,
          'skills' => char.skills.to_a.map { |one| [ one.name, one.prof_level ] }.sort,
          'feats' => DraftSheet.of(char).feats_by_bucket, 'choices' => Pf2e.pending_feat_choices(char),
          'spellbook' => magic&.spellbook, 'repertoire' => magic&.repertoire,
          'innate' => Pf2emagic::Entries.innate_grants(magic).map { |grant| grant['name'] }.sort,
          'font' => magic&.divine_font, 'makeshift' => Staves.makeshift_picks(char),
          'familiar' => Familiar.main_source(char) ? Familiar.details(char) : nil,
          'companion' => Companion.list(char).map { |one| [ one['type'], Companion.name_of(char, one) ] },
          'outstanding' => Chargen::Outstanding.items(char).map { |found| found['kind'] } }
      end

      def typed_twin(name)
        twin = yield
        builder = AutoBuilder.new(twin)
        @typed.each { |text| builder.run(text) }
        expect(builder.failures).to eq []
        twin
      end

      # ------------------------------------------------------------------------------
      # The walkthroughs
      # ------------------------------------------------------------------------------

      describe "a witch from step 1 to Done" do
        def witch_base
          [ [ 'ancestry', 'Gnome' ], [ 'heritage', 'Fey-Touched' ], [ 'background', 'Acolyte' ], [ 'charclass', 'Witch' ], [ 'alignment', 'BL' ] ]
        end

        # The first option of each piece of basic information still open, until none is.
        def choose_info
          witch_base.each { |element, value| act!('set_base_info', { 'element' => element, 'value' => value }, "cg/set #{element}=#{value}") }

          10.times do
            field = controls[:fields].find { |one| one[:value].nil? && one[:options].any? && one[:element] != 'deity' }
            return unless field

            act!('set_base_info', { 'element' => field[:element], 'value' => field[:options].first }, "cg/set #{field[:element]}=#{field[:options].first}")
          end
        end

        def fill(step)
          30.times do
            c = controls
            pick = if step == 'attributes'
                     source = c[:boosts].find { |found| found[:slots].any? { |slot| slot[:open] && slot[:options].any? } }
                     source && [ 'set_boost', { 'type' => source[:source], 'ability' => source[:slots].find { |slot| slot[:open] }[:options].first } ]
                   else
                     choice = c[:choices].find { |found| found[:selected].nil? }
                     if choice
                       [ 'train_skill', { 'type' => choice[:type], 'skill' => choice[:options].first } ]
                     elsif c[:free][:count].positive?
                       [ 'train_skill', { 'type' => 'free', 'skill' => c[:free][:candidates].first } ]
                     elsif c[:languages][:count].positive?
                       [ 'learn_language', { 'language' => c[:languages][:options].first } ]
                     end
                   end
            return unless pick

            action, args = pick
            typed = case action
                    when 'set_boost' then "boost/set #{args['type']}=#{args['ability']}"
                    when 'train_skill' then "skill/set #{args['type']}=#{args['skill']}"
                    else "lang/set #{args['language']}"
                    end
            act!(action, args, typed)
          end
          raise "the #{step} step never filled"
        end

        it "should match the same choices made with the commands" do
          @char = start("WebWitch")
          choose_info
          act!('commit_stage', { 'stage' => 'info' }, 'commit info')
          fill('attributes')
          act!('commit_stage', { 'stage' => 'attributes' }, 'commit attributes')
          fill('skills')
          act!('commit_stage', { 'stage' => 'skills' }, 'commit skills')
          expect(state[:step]).to eq 'feats'

          parts = controls[:parts].map { |part| part[:key] }
          expect(parts).to eq %w(feats spells familiar)
          expect(controls[:spells][:innate][:open].size).to eq 1

          finish_feats('name' => 'Smudge', 'species' => 'black cat')

          expect(state[:step]).to eq 'done'
          expect(Familiar.details(reread)['name']).to eq 'Smudge'
          expect(Pf2emagic::Entries.pending_innate(reread.magic)).to be_empty

          twin = typed_twin("TypedWitch") { start("TypedWitch") }
          expect(sheet(twin)).to eq sheet(@char)
        end
      end

      describe "an animal-order druid" do
        it "should match the same choices made with the commands, the companion's type and name included" do
          to_feats('Druid', name: 'WebDruid', specialty: 'Animal')
          start_typed = @typed.size

          expect(controls[:parts].map { |part| part[:key] }).to eq %w(feats companion)
          unnamed = controls[:companion][:name]
          expect(unnamed[:label]).to eq "Your companion's name" if unnamed

          act!('choose_option', { 'option' => 'Animal Companion', 'value' => 'Wolf' }, 'cg/option Animal Companion=Wolf')
          name = controls[:companion][:name]
          expect(name).to include(label: "Your wolf's name", value: nil, hint: t('pf2e.cg_web_companion_name_hint', :creature => 'wolf'))

          answer = act!('name_companion', { 'name' => 'Ash' }, 'companion/name Ash')
          expect(answer[:notices]).to eq [ 'You named your animal companion Ash.' ]
          expect(answer[:controls][:companion][:name][:value]).to eq 'Ash'

          finish_feats({})
          expect(state[:step]).to eq 'done'

          picks = @typed.drop(start_typed)
          twin = typed_twin("TypedDruid") do
            mine = @char
            to_feats('Druid', name: 'TypedDruid', specialty: 'Animal')
            built = @char
            @char = mine
            built
          end
          expect(@typed.drop(start_typed)).to eq picks
          expect(sheet(twin)).to eq sheet(@char)
        end
      end

      # ------------------------------------------------------------------------------
      # Spell lists
      # ------------------------------------------------------------------------------

      describe "a witch's spell lists" do
        before(:each) { to_feats('Witch', name: 'ListWitch', ancestry: 'Gnome', heritage: 'Fey-Touched') }

        it "should call the witch's spellbook the familiar's spells, and count each rank" do
          list = controls[:spells][:lists].first
          to_assign = reread.pf2_to_assign['spellbook']
          cantrips = to_assign['cantrip'].size
          firsts = to_assign['1'].size

          expect(list).to include(list: 'spellbook', class: 'witch', heading: 'Spells Your Familiar Knows', title: "Your Familiar's Spells")
          expect(list[:line]).to eq "Choose spells for your familiar: #{cantrips} cantrips and #{firsts} 1st-rank spells."
          expect(list[:open].map { |open| [ open[:rank], open[:heading], open[:line] ] })
            .to eq [ [ 'cantrip', 'Choose a Cantrip', "Choose #{cantrips} more cantrips." ],
                     [ '1', 'Choose a 1st-Rank Spell', "Choose #{firsts} more 1st-rank spells." ] ]
          expect(list[:spells]).to eq []
        end

        it "should list only spells addspell accepts, every one of them" do
          rows = every_row('spell:spellbook:1')
          listed = names(rows)
          expect(listed).to_not be_empty
          expect(rows.map { |row| row[:available] }.uniq).to eq [ true ]
          expect(rows.first[:key]).to eq "spell:#{rows.first[:name]}"

          refused = Pf2emagic.pickable_spells(reread, 'Witch', '1').keys.reject { |name| listed.include?(name) }
          expect(refused).to_not be_empty

          [ listed.first, listed.last ].each do |spell|
            outcome = ChargenStep.run(reread, 'learn_spell', 'class' => 'witch', 'rank' => '1', 'spell' => spell).outcome
            expect(outcome.ok?).to be(true), spell
            DraftJournal.move(reread, :undo)
          end

          refused.sample(5, random: Random.new(4)).each do |spell|
            expect(Pf2emagic.spell_refusal(reread, 'Witch', '1', nil, spell, true)).to_not be_nil, spell
          end
        end

        it "should find a spell by part of its name or a trait" do
          listed = names(every_row('spell:spellbook:cantrip'))
          some = listed.first

          expect(names(every_row('spell:spellbook:cantrip', filter: some.downcase[0, 4]))).to include some
          expect(names(every_row('spell:spellbook:cantrip', filter: 'zzzz'))).to eq []
        end

        it "should show a chosen spell with Replace, and list what could take its place" do
          spell = every_row('spell:spellbook:1').first[:name]
          answer = act!('learn_spell', { 'class' => 'witch', 'rank' => '1', 'spell' => spell }, nil)

          expect(answer[:notices]).to eq [ "You added #{spell} to your familiar's spells." ]
          row = answer[:controls][:spells][:lists].first[:spells].first
          expect(row).to include(rank: '1', rank_label: '1st', name: spell, key: "spell:#{spell}", element: 'spell:spellbook:1',
                                 replace_heading: "Replace #{spell}", replace_line: t('pf2e.cg_web_spell_replace_line', :spell => spell))

          swaps = names(every_row('spell:spellbook:1', replace: spell))
          expect(swaps).to_not include spell
          other = swaps.first

          answer = act!('learn_spell', { 'class' => 'witch', 'rank' => '1', 'spell' => other, 'old' => spell }, nil)
          expect(answer[:notices]).to eq [ "You replaced #{spell} with #{other} in your familiar's spells." ]
          expect(known_spells('Witch')).to include other
          expect(known_spells('Witch')).to_not include spell
        end

        it "should offer the innate cantrip the heritage grants, as addspell takes it" do
          innate = controls[:spells][:innate]
          expect(innate).to include(heading: 'Innate Spells', title: 'Your Innate Spells')
          expect(innate[:open].first).to include(rank: 'cantrip', element: 'spell:innate:cantrip', heading: 'Choose an Innate Spell',
                                                 line: t('pf2e.cg_web_innate_left_cantrip', :tradition => 'arcane'))

          rows = every_row('spell:innate:cantrip')
          rows.each { |row| expect(Array(Global.read_config('pf2e_spells', row[:name])['tradition'])).to include('arcane') }

          answer = act!('learn_innate_spell', { 'rank' => 'cantrip', 'spell' => rows.first[:name] }, nil)
          expect(answer[:notices]).to eq [ "You chose #{rows.first[:name]} as an innate spell." ]
          expect(answer[:controls][:spells][:innate][:open]).to eq []
          expect(names(answer[:controls][:spells][:innate][:spells])).to eq [ rows.first[:name] ]
          expect(names(every_row('spell:innate:cantrip', replace: rows.first[:name]))).to_not include rows.first[:name]
        end

        it "should word what's left for a witch's spells as the familiar's" do
          lines = controls[:left]

          expect(lines).to include t('pf2e.cg_web_left_familiar_spells')
          expect(lines).to include t('pf2e.cg_web_left_innate')
          expect(lines).to_not include t('pf2e.cg_web_left_spellbook')
        end

        it "should refuse a list it doesn't have" do
          expect(options('spell:repertoire:1')[:error]).to eq t('pf2e.cg_web_no_such_list')
          expect(options('spell:makeshift:cantrip')[:error]).to eq t('pf2e.cg_web_no_such_list')
          expect(options('spell:spellbook:9')[:error]).to eq t('pf2e.cg_web_no_such_list')
        end
      end

      it "should call a sorcerer's list a repertoire" do
        to_feats('Sorcerer', name: 'ListSorc')
        list = controls[:spells][:lists].first

        expect(list).to include(list: 'repertoire', class: 'sorcerer', heading: 'Repertoire', title: 'Your Repertoire')
        expect(list[:line]).to start_with 'You choose the spells in your repertoire: '
        expect(controls[:left]).to include t('pf2e.cg_web_left_repertoire')

        rows = every_row('spell:repertoire:1')
        outcome = ChargenStep.run(reread, 'learn_spell', 'class' => 'sorcerer', 'rank' => '1', 'spell' => rows.last[:name]).outcome
        expect(outcome.ok?).to be true
      end

      # ------------------------------------------------------------------------------
      # A divine font and a makeshift staff
      # ------------------------------------------------------------------------------

      describe "a cleric's divine font" do
        before(:each) { to_feats('Cleric', name: 'WebFont', deity: 'Angoron') }

        it "should offer the fonts the deity allows, and say which was chosen" do
          fonts = reread.pf2_to_assign['divine font']
          expect(fonts.size).to eq 2
          font = controls[:spells][:font]
          named = fonts.map { |one| Pf2e.pretty_string(one) }

          expect(font[:heading]).to eq 'Divine Font'
          expect(font[:options]).to eq fonts.map { |one| { value: one, label: Pf2e.pretty_string(one) } }
          expect(font[:line]).to eq t('pf2e.cg_web_left_divine_font', :options => named.join(' or '))
          expect(font[:chosen]).to be_nil
          expect(controls[:parts].map { |part| part[:key] }).to include 'spells'

          answer = act!('choose_divine_font', { 'font' => fonts.last }, "dfont #{fonts.last}")
          expect(answer[:notices]).to eq [ "You chose #{named.last} as your divine font." ]
          expect(answer[:controls][:spells][:font]).to include(chosen: t('pf2e.cg_web_font_chosen', :font => named.last), line: nil)
          expect(reread.magic.divine_font).to eq fonts.last
        end
      end

      describe "a Staff Nexus wizard's makeshift staff" do
        before(:each) { to_feats('Wizard', name: 'WebNexus', option: 'Staff Nexus') }

        it "should wait for the spellbook, then offer only its spells" do
          staff = controls[:spells][:makeshift]
          expect(staff).to include(heading: 'Makeshift Staff', title: 'Your Makeshift Staff', line: t('pf2e.cg_web_makeshift_line'),
                                   wait: t('pf2e.cg_web_makeshift_wait'))
          expect(staff[:open].map { |open| [ open[:element], open[:heading] ] })
            .to eq [ [ 'spell:makeshift:cantrip', "Choose the Staff's Cantrip" ], [ 'spell:makeshift:1', "Choose the Staff's 1st-Rank Spell" ] ]
          expect(every_row('spell:makeshift:cantrip')).to eq []

          cantrips = every_row('spell:spellbook:cantrip').first(2).map { |row| row[:name] }
          cantrips.each { |spell| act!('learn_spell', { 'class' => 'wizard', 'rank' => 'cantrip', 'spell' => spell }, nil) }

          expect(controls[:spells][:makeshift][:wait]).to eq t('pf2e.cg_web_makeshift_wait')
          expect(names(every_row('spell:makeshift:cantrip')).sort).to eq cantrips.sort
          expect(every_row('spell:makeshift:1')).to eq []

          first = every_row('spell:spellbook:1').first[:name]
          act!('learn_spell', { 'class' => 'wizard', 'rank' => '1', 'spell' => first }, nil)
          expect(controls[:spells][:makeshift][:wait]).to be_nil
          expect(names(every_row('spell:makeshift:1'))).to eq [ first ]

          answer = act!('choose_makeshift_spell', { 'rank' => 'cantrip', 'spell' => cantrips.first }, nil)
          expect(answer[:notices]).to eq [ "You chose #{cantrips.first} as your makeshift staff's cantrip." ]
          expect(Staves.makeshift_picks(reread)).to eq('cantrip' => cantrips.first)
          expect(names(answer[:controls][:spells][:makeshift][:spells])).to eq [ cantrips.first ]
          expect(names(every_row('spell:makeshift:cantrip', replace: cantrips.first))).to eq(Staves.spellbook_at(reread, 'cantrip').sort - [ cantrips.first ])
        end
      end

      # ------------------------------------------------------------------------------
      # The familiar
      # ------------------------------------------------------------------------------

      describe "a witch's familiar" do
        before(:each) { to_feats('Witch', name: 'FamWitch') }

        it "should offer its details, the forms, and the specific familiars it can be" do
          familiar = controls[:familiar]

          expect(familiar[:creature]).to eq 'familiar'
          expect(familiar[:title]).to eq 'Your Familiar'
          expect(familiar[:fields].map { |one| [ one[:field], one[:label] ] }).to eq [ %w(name Name), %w(species Species), %w(form Form) ]
          expect(familiar[:fields].last[:options].map { |one| one[:value] }).to eq Familiar::Details.forms
          expect(familiar[:fields].first[:hint]).to eq t('pf2e.cg_web_familiar_name_hint', :creature => 'familiar')
          expect(familiar[:specific][:options].first).to eq 'None'
          expect(familiar[:specific][:options].drop(1)).to eq(Familiar::Choices.specific_names.select { |name| Familiar::Choices.specific(reread, name).ok? })
          expect(familiar[:specific][:options]).to include 'Poppet'
          expect(familiar[:pet]).to be_nil
          expect(familiar[:approval]).to eq t('pf2e.cg_web_familiar_approval', :creature => 'familiar')
        end

        it "should set a detail and a specific familiar, and say so" do
          answer = act!('set_familiar_detail', { 'field' => 'name', 'value' => 'Smudge' }, nil)
          expect(answer[:notices]).to eq [ "You set your familiar's name to Smudge." ]
          expect(answer[:controls][:familiar][:fields].first[:value]).to eq 'Smudge'

          answer = act!('choose_specific_familiar', { 'name' => 'Poppet' }, nil)
          expect(answer[:notices]).to eq [ 'You chose Poppet as your specific familiar.' ]
          expect(answer[:controls][:familiar][:specific][:value]).to eq 'Poppet'
          expect(answer[:controls][:familiar][:choices]).to eq []
          expect(act('choose_specific_familiar', { 'name' => 'Pipefox' })[:refused]).to eq t('pf2e.familiar_specific_uses', :name => 'Pipefox', :uses => 5, :count => 3)

          # A familiar with more abilities could be a Pipefox, which asks for a skill.
          Familiar.change!(reread, 'spec') { |pending| pending['specific'] = 'Pipefox' }
          choices = controls[:familiar][:choices]
          expect(choices.map { |one| one[:word] }).to include 'skill'
          skill = choices.find { |one| one[:word] == 'skill' }

          answer = act!('make_familiar_choice', { 'choice' => 'skill', 'answer' => skill[:options].first }, nil)
          expect(answer[:controls][:familiar][:choices].find { |one| one[:word] == 'skill' }[:value]).to eq skill[:options].first
          expect(answer[:controls][:familiar][:rows].map { |row| row[:label] }).to include 'Name'
        end

        it "should word what's left for a familiar" do
          expect(controls[:left]).to include t('pf2e.cg_web_left_familiar', :missing => 'name, species, and form')
        end
      end

      describe "a pet" do
        before(:each) do
          to_feats('Fighter', name: 'WebPet', ancestry: 'Human', heritage: 'Versatile')
          act!('select_feat', { 'type' => 'general', 'feat' => 'Pet' }, nil)
        end

        it "should offer its two abilities and the speeds Fast Movement can raise" do
          familiar = controls[:familiar]

          expect(familiar[:creature]).to eq 'pet'
          expect(familiar[:title]).to eq 'Your Pet'
          expect(familiar[:specific]).to be_nil
          expect(familiar[:pet][:options]).to eq Familiar::Choices.pet_ability_names
          expect(familiar[:pet][:speeds]['Climber']).to eq Familiar::Choices.speeds_with(reread, [ { 'name' => 'Climber' } ])
          expect(familiar[:pet][:hint]).to eq t('pf2e.cg_web_pet_abilities_hint')
          expect(controls[:parts].map { |part| part[:key] }).to eq %w(feats familiar)

          answer = act!('choose_pet_abilities', { 'abilities' => 'Fast Movement (land), Tough' }, nil)
          expect(answer[:refused]).to be_nil
          expect(answer[:controls][:familiar][:pet][:value]).to eq [ { 'name' => 'Fast Movement', 'choice' => 'land' }, { 'name' => 'Tough' } ]
        end
      end

      it "should show no Spells or Familiar part to a fighter" do
        to_feats('Fighter', name: 'Plain')

        expect(controls[:parts].map { |part| part[:key] }).to eq %w(feats)
        expect(controls[:spells]).to be_nil
        expect(controls[:familiar]).to be_nil
      end
    end
  end
end
