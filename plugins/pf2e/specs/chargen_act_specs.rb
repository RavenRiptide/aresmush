require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Making chargen choices from the portal's tab: steps 1 to 3 through `pf2ChargenAct`, taking them back with
    # Undo and Back, and who may make them. A character built on the tab ends up with the same sheet as one
    # given the same choices through the commands.
    describe "chargen choices on the portal", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @chars = []
        @char = start("WebAct")
        @picks = []

        allow(Website).to receive(:check_login).and_return(nil)
        allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(false)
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

      def reread
        Character[@char.id]
      end

      def request(args, viewer)
        double(:args => { 'id' => @char.id }.merge(args), :enactor => viewer || reread)
      end

      def act(action, args = {}, viewer = nil)
        @picks << [ action, args ]
        PF2ChargenActHandler.new.handle(request({ 'action' => action, 'args' => args }, viewer))
      end

      def state(viewer: nil)
        PF2ChargenStateHandler.new.handle(request({}, viewer))
      end

      def undo(viewer: nil)
        PF2ChargenUndoHandler.new.handle(request({}, viewer))
      end

      def redo_change
        PF2ChargenRedoHandler.new.handle(request({}, nil))
      end

      BASE = [ [ 'ancestry', 'Khazad' ], [ 'heritage', 'Forge' ], [ 'background', 'Acolyte' ], [ 'charclass', 'Druid' ],
               [ 'alignment', 'BL' ], [ 'specialize', 'Animal' ] ].freeze

      def choose_info
        BASE.each { |element, value| expect(act('set_base_info', 'element' => element, 'value' => value)).to_not have_key(:refused) }
      end

      # Takes the first option the tab offers for each open choice, until none is left.
      def fill(step)
        20.times do
          controls = state[:controls]
          pick = step == 'attributes' ? open_boost(controls) : open_skill_pick(controls)
          return unless pick

          answer = act(*pick)
          expect(answer[:refused]).to be_nil, "#{pick.inspect}: #{answer[:refused]}"
        end

        raise "the #{step} step never filled"
      end

      def open_boost(controls)
        source = controls[:boosts].find { |found| found[:slots].any? { |slot| slot[:open] && slot[:options].any? } }
        return nil unless source

        [ 'set_boost', { 'type' => source[:source], 'ability' => source[:slots].find { |slot| slot[:open] }[:options].first } ]
      end

      def open_skill_pick(controls)
        choice = controls[:choices].find { |found| found[:selected].nil? }
        return [ 'train_skill', { 'type' => choice[:type], 'skill' => choice[:options].first } ] if choice
        return [ 'train_skill', { 'type' => 'free', 'skill' => controls[:free][:candidates].first } ] if controls[:free][:count].positive?

        languages = controls[:languages]
        return [ 'learn_language', { 'language' => languages[:options].first } ] if languages[:count].positive?

        nil
      end

      def walk_to_feats
        choose_info
        act('commit_stage', 'stage' => 'info')
        fill('attributes')
        act('commit_stage', 'stage' => 'attributes')
        fill('skills')
        act('commit_stage', 'stage' => 'skills')
      end

      # The same choices as typed commands.
      TYPED = {
        'set_base_info' => lambda { |args| "cg/set #{args['element']}=#{args['value']}" },
        'set_boost' => lambda { |args| "boost/set #{args['type']}=#{args['ability']}" },
        'train_skill' => lambda { |args| "skill/set #{args['type']}=#{args['skill']}" },
        'learn_language' => lambda { |args| "lang/set #{args['language']}" },
        'commit_stage' => lambda { |args| "commit #{args['stage']}" }
      }.freeze

      def sheet(char)
        char = Character[char.id]

        { 'base' => char.pf2_base_info, 'faith' => char.pf2_faith.except('edicts', 'anathema'), 'boosts' => char.pf2_boosts_working,
          'to_assign' => char.pf2_to_assign, 'checkpoint' => char.pf2_checkpoint,
          'locks' => [ char.pf2_baseinfo_locked, char.pf2_abilities_locked, char.pf2_skills_locked ],
          'skills' => char.skills.to_a.map { |skill| [ skill.name, skill.prof_level ] }.sort,
          'abilities' => char.abilities.to_a.map { |ability| [ ability.name, ability.base_val ] }.sort,
          'languages' => DraftSheet.of(char).languages.sort, 'feats' => DraftSheet.of(char).feats_by_bucket }
      end

      describe "building a character" do
        it "should match the same choices made with the commands" do
          walk_to_feats
          expect(state[:step]).to eq 'feats'

          typed = start("Typed")
          builder = AutoBuilder.new(typed)
          @picks.each { |action, args| builder.run(TYPED.fetch(action).call(args)) }

          expect(builder.failures).to eq []
          expect(sheet(typed)).to eq sheet(@char)
        end

        it "should show each piece of basic information once what it depends on is chosen" do
          fields = ->(view) { view[:controls][:fields].map { |field| field[:element] } }

          expect(fields.call(state)).to_not include 'heritage', 'specialize'

          act('set_base_info', 'element' => 'ancestry', 'value' => 'Khazad')
          act('set_base_info', 'element' => 'charclass', 'value' => 'Druid')
          view = state

          expect(fields.call(view)).to include 'heritage', 'specialize'
          expect(view[:controls][:fields].find { |field| field[:element] == 'specialize' }[:label]).to eq 'Order'
        end

        it "should group the basic information under Ancestry, Background, Class, and Faith" do
          act('set_base_info', 'element' => 'ancestry', 'value' => 'Khazad')
          act('set_base_info', 'element' => 'charclass', 'value' => 'Druid')
          controls = state[:controls]
          sections = controls[:sections].map { |section| [ section[:label], section[:fields].map { |field| field[:element] } ] }

          expect(sections.map(&:first)).to eq [ 'Ancestry', 'Background', 'Class', 'Faith' ]
          expect(sections.to_h['Ancestry']).to eq [ 'ancestry', 'heritage' ]
          expect(sections.to_h['Class']).to eq [ 'charclass', 'specialize' ]
          expect(sections.flat_map(&:last)).to eq controls[:fields].map { |field| field[:element] }
        end

        # A druid needs no deity, but may follow one.
        it "should offer a deity to a character who doesn't need one" do
          act('set_base_info', 'element' => 'charclass', 'value' => 'Druid')
          act('set_base_info', 'element' => 'background', 'value' => 'Astrologer')

          deity = state[:controls][:fields].find { |field| field[:element] == 'deity' }

          expect(ChargenControls.needs_deity?(CharState.of(reread), reread.pf2_base_info)).to be false
          expect(deity[:options]).to eq Global.read_config('pf2e_deities').keys.sort
          expect(deity[:value]).to be_nil
        end

        # Raised by Belief reads its grants off the character's deity.
        it "should ask for a deity when the background needs one, and not finish without it" do
          expect(Global.read_config('pf2e_background', 'Raised by Belief', 'requires_deity')).to be true

          BASE.each { |element, value| act('set_base_info', 'element' => element, 'value' => element == 'background' ? 'Raised by Belief' : value) }
          controls = state[:controls]

          expect(controls[:fields].map { |field| field[:element] }).to include 'deity'
          expect(controls[:notes]).to_not include t('pf2e.cg_web_no_deity')
          expect(controls[:next][:ready]).to be false
          expect(controls[:next][:lines]).to include t('pf2e.missing_deity')
        end

        it "should offer a champion a sanctification" do
          act('set_base_info', 'element' => 'charclass', 'value' => 'Champion')

          field = state[:controls][:fields].find { |found| found[:element] == 'sanctification' }

          expect(field).to_not be_nil
          expect(field[:options]).to_not be_empty
        end

        it "should show a cleric's sanctification before a deity, waiting for one" do
          act('set_base_info', 'element' => 'charclass', 'value' => 'Cleric')

          field = state[:controls][:fields].find { |found| found[:element] == 'sanctification' }

          expect(field).to include(options: [], waiting: t('pf2e.cg_web_sanctification_wait'))
        end

        it "should offer a cleric a sanctification once they choose a deity" do
          act('set_base_info', 'element' => 'charclass', 'value' => 'Cleric')
          deity = Global.read_config('pf2e_deities').find { |_name, details| Array((details || {})['allowed_sanctifications']).any? }&.first
          expect(deity).to_not be_nil

          act('set_base_info', 'element' => 'deity', 'value' => deity)
          field = state[:controls][:fields].find { |found| found[:element] == 'sanctification' }

          expect(field).to_not be_nil
          expect(field[:options]).to eq Global.read_config('pf2e_deities', deity, 'allowed_sanctifications')
        end

        it "should send how the fields open apart from the notes under them" do
          controls = state[:controls]

          expect(controls[:intro]).to eq t('pf2e.cg_web_info_hint')
          expect(controls[:notes]).to_not include t('pf2e.cg_web_info_hint')
        end

        it "should say what's left before a step can be finished, and let it finish once nothing is" do
          act('set_base_info', 'element' => 'ancestry', 'value' => 'Khazad')
          finish = state[:controls][:next]

          expect(finish[:ready]).to be false
          expect(finish[:lines]).to include t('pf2e.missing_heritage')

          choose_info

          expect(state[:controls][:next][:ready]).to be true
        end

        it "should tell the player the stage is locked in, and name the choice it opened" do
          choose_info

          answer = act('commit_stage', 'stage' => 'info')

          expect(answer[:notices].first).to eq t('pf2e.cg_web_locked_info')
          expect(answer[:notices].last).to include 'Voice of Nature'
          expect(answer[:step]).to eq 'attributes'
        end

        it "should offer each boost only the attributes the game would take there" do
          choose_info
          act('commit_stage', 'stage' => 'info')

          free = state[:controls][:boosts].find { |source| source[:source] == 'free' }
          act('set_boost', 'type' => 'free', 'ability' => 'Strength')
          after = state[:controls][:boosts].find { |source| source[:source] == 'free' }

          expect(free[:slots].first[:options]).to include 'Strength'
          expect(after[:slots].first).to eq(value: 'Strength')
          expect(after[:slots].last[:options]).to_not include 'Strength'
        end

        it "should word what's left without commands" do
          choose_info
          act('commit_stage', 'stage' => 'info')

          lines = state[:controls][:next][:lines]

          expect(lines).to include t('pf2e.cg_web_left_boosts', :category => 'free')
          expect(lines.join(' ')).to_not include 'boost/set'
        end

        it "should say whether each language is common or uncommon, in the list and once learned" do
          choose_info
          act('commit_stage', 'stage' => 'info')
          fill('attributes')
          act('commit_stage', 'stage' => 'attributes')

          languages = state[:controls][:languages]
          expect(languages[:groups].map { |group| group[:label] }).to eq [ 'Common', 'Uncommon' ]
          expect(languages[:groups].flat_map { |group| group[:options] }.sort).to eq languages[:options]

          uncommon = languages[:groups].last[:options].first
          act('learn_language', 'language' => uncommon)

          learned = state[:controls][:languages][:known].find { |found| found[:name] == uncommon }
          expect(learned).to include(rarity: 'Uncommon', removable: true)
          expect(state[:controls][:languages][:known].find { |found| found[:name] == 'Kamin' }).to include(rarity: 'Common')
        end

        it "should let the player remove a skill and a language they chose" do
          choose_info
          act('commit_stage', 'stage' => 'info')
          fill('attributes')
          act('commit_stage', 'stage' => 'attributes')
          fill('skills')

          controls = state[:controls]
          chosen = controls[:trained].find { |skill| skill[:remove] }
          language = controls[:languages][:known].find { |found| found[:removable] }

          act('untrain_skill', 'type' => chosen[:remove], 'skill' => chosen[:name])
          act('forget_language', 'language' => language[:name]) if language

          expect(Pf2eSkills.find_skill(chosen[:name], reread).prof_level).to eq 'untrained'
          expect(DraftSheet.of(reread).languages).to_not include language[:name] if language
          expect(state[:controls][:free][:line]).to eq t('pf2e.cg_web_free_skills', :count => 1) if chosen[:remove] == 'free'
        end
      end

      describe "taking choices back" do
        it "should undo and redo the last choice, saying what it was" do
          choose_info

          expect(state[:undo][:note]).to eq t('pf2e.cg_web_undo', :action => 'set your order to Animal')

          answer = undo

          expect(answer[:notices]).to eq [ 'Taken back: set your order to Animal.' ]
          expect(reread.pf2_base_info['specialize']).to be_blank
          expect(answer[:undo][:can_redo]).to be true

          redo_change

          expect(reread.pf2_base_info['specialize']).to eq 'Animal'
        end

        it "should go back a step, clearing what came after it" do
          choose_info
          act('commit_stage', 'stage' => 'info')
          act('set_boost', 'type' => 'free', 'ability' => 'Strength')

          answer = act('restore_stage', 'checkpoint' => 'info')

          expect(answer[:step]).to eq 'info'
          expect(reread.pf2_baseinfo_locked).to_not be true
          expect(answer[:controls][:back]).to be_nil
        end

        it "should offer Back from the attributes step with its warning" do
          choose_info
          act('commit_stage', 'stage' => 'info')

          expect(state[:controls][:back]).to include(checkpoint: 'info', warning: t('pf2e.cg_web_back_info'))
        end
      end

      describe "who may choose" do
        def other(name)
          found = Character.create(:name => "#{name}#{rand(100000)}")
          @chars << found
          found
        end

        it "should refuse staff, who see the tab without its controls" do
          allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(true)
          staff = other("Staff")

          expect(act('set_base_info', { 'element' => 'ancestry', 'value' => 'Khazad' }, staff)).to eq(error: t('dispatcher.not_allowed'))
          expect(undo(viewer: staff)).to eq(error: t('dispatcher.not_allowed'))

          view = state(viewer: staff)

          expect(view[:editable]).to be false
          expect(view[:controls]).to be_nil
          expect(view[:undo]).to be_nil
        end

        it "should refuse another player" do
          expect(act('set_base_info', { 'element' => 'ancestry', 'value' => 'Khazad' }, other("Nosy"))).to eq(error: t('dispatcher.not_allowed'))
        end

        it "should refuse while the application is submitted, and say why" do
          @char.update(:chargen_locked => true)

          expect(act('set_base_info', 'element' => 'ancestry', 'value' => 'Khazad')).to eq(error: t('chargen.app_in_progress'))
          expect(state[:controls]).to be_nil
          expect(state[:notes][:locked]).to eq t('chargen.app_in_progress')
        end

        it "should refuse a full reset, which stays in the game" do
          answer = act('reset_chargen', 'confirm' => 'true')

          expect(answer).to eq(error: t('pf2e.unknown_action', :action => 'reset_chargen'))
        end

        it "should hand back a refused choice with the view" do
          answer = act('set_base_info', 'element' => 'heritage', 'value' => 'Forge')

          expect(answer[:refused]).to eq ChargenView.plain(t('pf2e.ancestry_not_set'))
          expect(answer[:step]).to eq 'info'
        end
      end
    end
  end
end
