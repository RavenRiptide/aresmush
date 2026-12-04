require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Step 4 on the portal's tab: the feat and choice lists `pf2ChargenOptions` offers, and feats, choices, a
    # reopened skill, the companion's type, and Back through `pf2ChargenAct`. A character finished on the tab
    # ends up with the same sheet as one given the same choices through the commands.
    describe "chargen feats on the portal", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)
        allow(Website).to receive(:check_login).and_return(nil)
        allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(false)

        @chars = []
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

      # A Khazad druid with an Acolyte background, standing at step 4, built through the commands. The druid's
      # order is `specialty`.
      def to_feats(name = "WebFeat", specialty: 'Animal')
        char = start(name)
        builder = AutoBuilder.new(char)
        @typed = [ 'ancestry=Khazad', 'heritage=Forge', 'background=Acolyte', 'charclass=Druid', 'alignment=BL',
                   "specialize=#{specialty}" ].map { |pick| "cg/set #{pick}" }
        @typed.each { |text| builder.run(text) }
        builder.run("commit info")
        @typed << "commit info"

        builder.assign_boosts
        builder.run("commit attributes")

        Array(reread(char).pf2_to_assign['open skills']).count('open').times do
          skill = reread(char).skills.to_a.sort_by(&:name).find { |one| one.prof_level == 'untrained' && !Pf2e.lore_skill?(one.name) }.name
          builder.run("skill/set free=#{skill}")
        end

        Array(reread(char).pf2_to_assign['open languages']).count('open').times do
          held = DraftSheet.of(reread(char)).languages
          builder.run("lang/set #{Chargen::Languages.selectable(CharState.of(reread(char))).find { |one| !held.include?(one) }}")
        end

        builder.run("commit skills")
        expect(builder.failures).to eq []

        reread(char)
      end

      def request(args, viewer = nil)
        double(:args => { 'id' => @char.id }.merge(args), :enactor => viewer || reread)
      end

      def act(action, args = {})
        PF2ChargenActHandler.new.handle(request({ 'action' => action, 'args' => args }))
      end

      def state
        PF2ChargenStateHandler.new.handle(request({}))
      end

      def options(element, filter: '', page: 1, all: false, viewer: nil)
        PF2ChargenOptionsHandler.new.handle(request({ 'element' => element, 'filter' => filter, 'page' => page.to_s,
                                                      'all' => all.to_s }, viewer))
      end

      # Every row of a list, page by page.
      def every_row(element, filter: '', all: false)
        rows = []
        (1..50).each do |page|
          answer = options(element, filter: filter, page: page, all: all)
          rows.concat(answer[:rows])
          return rows unless answer[:more]
        end
        raise "#{element} never ran out of pages"
      end

      def names(rows)
        rows.map { |row| row[:name] }
      end

      describe "the feats a slot offers" do
        before(:each) { @char = to_feats }

        it "should offer exactly the feats the game lets them select" do
          expect(names(every_row('feat:ancestry'))).to eq Pf2e.get_feat_options(reread, 'ancestry')
        end

        it "should mark each with its card and leave the reason out" do
          row = every_row('feat:ancestry').find { |found| found[:name] == 'Khazadi Lore' }

          expect(row).to include(key: 'feat:Khazadi Lore', available: true, reason: nil)
        end

        it "should also show the feats they can't select yet, each with the reason" do
          expect(Pf2eSkills.get_skill_prof(reread, 'Medicine')).to eq 'untrained'

          row = every_row('feat:skill', filter: 'battle medicine', all: true).first

          expect(row).to include(name: 'Battle Medicine', available: false)
          expect(row[:reason]).to eq t('pf2e.cg_web_feat_needs', :needs => 'trained in Medicine')
        end

        it "should never show a lineage feat for another heritage" do
          expect(names(every_row('feat:ancestry', all: true))).to_not include 'Angelkin'
        end

        it "should never show a feat that needs another heritage or subclass, which only Basic Information changes" do
          expect(Global.read_config('pf2e_feats', 'Ashen One Lore')['prereq']['heritage']).to eq 'Ashen One'
          expect(Global.read_config('pf2e_feats', 'Storm Born')['prereq']['specialize']).to eq 'storm'

          expect(names(every_row('feat:ancestry', all: true))).to_not include 'Ashen One Lore'
          expect(names(every_row('feat:charclass', all: true))).to_not include 'Storm Born'
          expect(names(every_row('feat:skill', filter: 'battle medicine', all: true))).to eq [ 'Battle Medicine' ]
        end

        it "should never show another ancestry's feats, or feats above their level" do
          shown = names(every_row('feat:ancestry', all: true))

          expect(shown).to_not include 'Sildanyari Lore'
          higher = Global.read_config('pf2e_feats').select { |_name, details| Array(details['assoc_ancestry']).include?('Khazad') && details['prereq']['level'].to_i > 1 }
          expect(higher).to_not be_empty
          expect(shown & higher.keys).to eq []
        end

        it "should find a feat by part of its name or by a trait" do
          expect(names(every_row('feat:ancestry', filter: 'lore'))).to eq [ 'Khazadi Lore' ]
          khazadi = Pf2e.get_feat_options(reread, 'ancestry').select { |name| Array(Global.read_config('pf2e_feats', name)['traits']).include?('khazad') }

          expect(khazadi).to_not be_empty
          expect(names(every_row('feat:ancestry', filter: 'KHAZAD'))).to eq khazadi
        end

        it "should page a long list" do
          first = options('feat:skill')
          second = options('feat:skill', page: 2)

          expect(first[:rows].size).to eq ChargenOptions::PAGE
          expect(first[:more]).to be true
          expect(names(first[:rows]) & names(second[:rows])).to eq []
        end

        it "should say which skills a feat gives that they already have" do
          row = every_row('feat:ancestry').find { |found| found[:name] == 'Khazadi Lore' }

          expect(row[:reopens]).to include 'Religion'
          expect(row[:note]).to eq t('pf2e.cg_web_feat_reopens', :skills => row[:reopens].to_sentence)
        end

        it "should refuse a list it doesn't know" do
          expect(options('feat:nonsense')[:error]).to eq t('pf2e.cg_web_no_such_list')
          expect(options('spells')[:error]).to eq t('pf2e.cg_web_no_such_list')
        end

        it "should refuse staff, who see the tab without its controls" do
          staff = start("Staff")
          allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(true)

          expect(options('feat:ancestry', viewer: staff)[:error]).to eq t('dispatcher.not_allowed')
        end
      end

      describe "the options a choice offers" do
        it "should offer what cg/option takes, each feat with its card" do
          @char = to_feats

          rows = every_row('choice:Voice of Nature')

          expect(names(rows)).to eq [ 'Animal Empathy', 'Plant Empathy' ]
          expect(rows.map { |row| row[:key] }).to eq [ 'feat:Animal Empathy', 'feat:Plant Empathy' ]
          expect(rows.map { |row| row[:available] }.uniq).to eq [ true ]
        end

        it "should show an uncommon companion type they can't choose, and never Riding Drake" do
          @char = to_feats

          rows = every_row('choice:Animal Companion')
          sapling = rows.find { |row| row[:name] == 'Arboreal Sapling' }

          expect(names(rows)).to include 'Wolf'
          expect(names(rows).grep(/Riding Drake/)).to eq []
          expect(sapling[:available]).to be false
          expect(sapling[:reason]).to eq t('pf2e.cg_web_companion_needs', :type => 'Arboreal Sapling', :needs => 'leaf order')
          expect(names(rows.select { |row| row[:available] })).to eq Pf2e.choice_options(reread, 'Animal Companion', Pf2e.validate_feat_choice(reread, 'Animal Companion')[1])
        end
      end

      describe "step 4's controls" do
        before(:each) { @char = to_feats }

        it "should lay out the open feat, the choices, and the companion's type" do
          controls = state[:controls]
          ancestry = controls[:slots].find { |slot| slot[:type] == 'ancestry' }

          expect(ancestry).to include(open: 1, line: t('pf2e.cg_web_left_feat', :type => 'ancestry'), heading: 'Choose an Ancestry Feat',
                                      element: 'feat:ancestry')
          voice = controls[:choices].find { |choice| choice[:name] == 'Voice of Nature' }
          expect(names(voice[:rows])).to eq [ 'Animal Empathy', 'Plant Empathy' ]
          expect(controls[:choices].map { |choice| choice[:name] }).to_not include 'Animal Companion'
          expect(controls[:companion]).to include(choice: 'Animal Companion', element: 'choice:Animal Companion')
          expect(controls[:featskills]).to be_nil
        end

        it "should offer Back to the skills step and no Next" do
          controls = state[:controls]

          expect(controls[:next]).to be_nil
          expect(controls[:back]).to include(checkpoint: 'skills', warning: t('pf2e.cg_web_back_skills'))
        end
      end

      describe "choosing on step 4" do
        before(:each) { @char = to_feats }

        it "should match the same choices made with the commands" do
          picks = []

          answer = act('select_feat', 'type' => 'ancestry', 'feat' => 'Khazadi Lore')
          picks << "cg/feat ancestry=Khazadi Lore"
          expect(answer[:refused]).to be_nil

          Array(reread.pf2_to_assign['open skills']).count('open').times do
            skill = state[:controls][:featskills][:candidates].first
            act('train_skill', 'type' => 'free', 'skill' => skill)
            picks << "skill/set free=#{skill}"
          end
          act('commit_stage', 'stage' => 'featskills')
          picks << "commit featskills"
          act('choose_option', 'option' => 'Voice of Nature', 'value' => 'Animal Empathy')
          picks << "cg/option Voice of Nature=Animal Empathy"
          answer = act('choose_option', 'option' => 'Animal Companion', 'value' => 'Wolf')
          picks << "cg/option Animal Companion=Wolf"
          expect(answer[:refused]).to be_nil

          typed = to_feats("Typed")
          builder = AutoBuilder.new(typed)
          picks.each { |text| builder.run(text) }
          expect(builder.failures).to eq []

          sheet = lambda do |char|
            char = reread(char)
            { 'to_assign' => char.pf2_to_assign, 'locks' => char.pf2_skills_locked, 'checkpoint' => char.pf2_checkpoint,
              'skills' => char.skills.to_a.map { |one| [ one.name, one.prof_level ] }.sort,
              'feats' => DraftSheet.of(char).feats_by_bucket, 'choices' => Pf2e.pending_feat_choices(char),
              'companion' => Companion.list(char).map { |one| one['type'] } }
          end

          expect(sheet.call(@char)).to eq sheet.call(typed)
        end

        it "should say what was selected and what was chosen" do
          expect(act('select_feat', 'type' => 'ancestry', 'feat' => 'Khazadi Doughtiness')[:notices]).to eq [ t('pf2e.cg_web_took_feat', :feat => 'Khazadi Doughtiness') ]
          expect(act('choose_option', 'option' => 'Voice of Nature', 'value' => 'Plant Empathy')[:notices])
            .to eq [ t('pf2e.cg_web_chose_option', :value => 'Plant Empathy', :choice => 'Voice of Nature') ]
        end

        it "should ask for the reopened skill before another feat, and lock the skills in again" do
          answer = act('select_feat', 'type' => 'ancestry', 'feat' => 'Khazadi Lore')
          featskills = answer[:controls][:featskills]

          expect(featskills).to include(line: t('pf2e.cg_web_featskills'), ready: false)
          expect(featskills[:candidates]).to_not include 'Religion'
          expect(act('select_feat', 'type' => 'general', 'feat' => 'Toughness')[:refused]).to eq ChargenView.plain(t('pf2e.lock_skills_first'))

          Array(reread.pf2_to_assign['open skills']).count('open').times do
            act('train_skill', 'type' => 'free', 'skill' => state[:controls][:featskills][:candidates].first)
          end
          expect(state[:controls][:featskills][:ready]).to be true

          answer = act('commit_stage', 'stage' => 'featskills')

          expect(answer[:notices]).to eq [ t('pf2e.cg_web_locked_featskills') ]
          expect(answer[:controls][:featskills]).to be_nil
          expect(reread.pf2_skills_locked).to be true
        end

        it "should keep a choice on the page once it's made, with what was chosen and its card" do
          answer = act('choose_option', 'option' => 'Voice of Nature', 'value' => 'Animal Empathy')
          voice = answer[:controls][:choices].find { |choice| choice[:name] == 'Voice of Nature' }

          expect(voice).to include(left: 0, rows: nil, made: t('pf2e.cg_web_choice_made', :picks => 'Animal Empathy'))
          expect(voice[:picks]).to eq [ { name: 'Animal Empathy', key: 'feat:Animal Empathy' } ]
        end

        it "should leave a chosen companion type to the companion's part" do
          answer = act('choose_option', 'option' => 'Animal Companion', 'value' => 'Wolf')

          expect(answer[:controls][:choices].map { |choice| choice[:name] }).to_not include 'Animal Companion'
          expect(answer[:controls][:words][:companion_go]).to be_nil
        end

        it "should show the companion's stats once its type is chosen" do
          answer = act('choose_option', 'option' => 'Animal Companion', 'value' => 'Wolf')
          companion = answer[:controls][:companion]

          expect(companion[:rows]).to be_nil
          expect(companion[:stats][:title]).to eq 'Young Wolf'
          expect(companion[:stats][:line]).to eq t('pf2e.cg_web_companion_stats', :type => 'wolf')
          expect(companion[:stats][:facts].map { |fact| fact[:label] }).to include 'Size', 'Hit Points', 'Speed', 'Jaws', 'Trained in', 'Support benefit'
        end

        it "should refuse an uncommon type they can't choose, as cg/option does" do
          answer = act('choose_option', 'option' => 'Animal Companion', 'value' => 'Arboreal Sapling')

          expect(answer[:refused]).to_not be_nil
          expect(Pf2e.pending_feat_choices(reread)['Animal Companion']).to eq [ 'open' ]
        end

        it "should go back to the skills step, clearing the feats" do
          act('select_feat', 'type' => 'ancestry', 'feat' => 'Khazadi Doughtiness')

          answer = act('restore_stage', 'checkpoint' => 'skills')

          expect(answer[:step]).to eq 'skills'
          expect(DraftSheet.of(reread).feat_names).to_not include 'KHAZADI DOUGHTINESS'
        end
      end
    end
  end
end
