require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # What chargen still owes before a sheet is finished.
    #
    # cg/review, the commit gates, sheet_complete?, the app screen, and the submit refusal all read
    # Chargen::Outstanding, so each open pick here has to be visible to every one of them.
    describe Chargen::Outstanding do

      before(:each) do
        allow(AresMUSH::Locale).to receive(:translate) do |key, **args|
          args.empty? ? key.to_s : "#{key} #{args.sort.map { |k, v| "#{k}=#{v}" }.join(' ')}"
        end
        allow(Familiar).to receive(:unfinished).and_return([])
        allow(Familiar::Choices).to receive(:plain_pet?).and_return(false)
        allow(Companion).to receive(:unfinished_name?).and_return(false)
      end

      CG_TODO_FINISHED_BOOSTS = { 'ancestry' => [ 'Wisdom', 'Dexterity' ], 'background' => [ 'Wisdom', 'Constitution' ],
                          'charclass' => [ 'Wisdom' ], 'free' => [ 'Wisdom', 'Dexterity', 'Intelligence', 'Constitution' ] }.freeze

      def ability(name, score)
        double(:name => name, :base_val => score)
      end

      def char_with(to_assign: {}, boosts: CG_TODO_FINISHED_BOOSTS, checkpoint: 'skills', skills_locked: true,
                    baseinfo_locked: true, scores: { 'Wisdom' => 18 }, magic: nil)
        double(:pf2_to_assign => to_assign, :pf2_boosts_working => boosts, :pf2_checkpoint => checkpoint,
               :pf2_skills_locked => skills_locked, :pf2_baseinfo_locked => baseinfo_locked,
               :abilities => scores.map { |name, score| ability(name, score) }, :magic => magic,
               :pf2_base_info => { 'charclass' => 'Druid' })
      end

      def kinds(char)
        Chargen::Outstanding.items(char).map { |found| found['kind'] }
      end

      it "should owe nothing for a finished sheet" do
        expect(Chargen::Outstanding.none?(char_with)).to be true
      end

      it "should have a row for every kind it reports, with the step that finishes it" do
        expect(Chargen::Outstanding::KINDS.uniq.size).to eq Chargen::Outstanding::ROWS.size

        steps = Chargen::Outstanding::ROWS.map { |row| row['step'] }.compact.uniq
        expect(steps - %w{attributes skills feats}).to be_empty
      end

      describe "the stage they're at" do
        it "should ask them to lock in each step they haven't committed" do
          expect(Chargen::Outstanding.items(char_with(checkpoint: 'start', baseinfo_locked: false)).last['command']).to eq 'commit info'
          expect(Chargen::Outstanding.items(char_with(checkpoint: 'info')).last['command']).to eq 'commit attributes'
          expect(Chargen::Outstanding.items(char_with(checkpoint: 'abilities')).last['command']).to eq 'commit skills'
        end

        it "should ask them to lock their skills again after a feat reopened them" do
          found = Chargen::Outstanding.items(char_with(checkpoint: 'featskills', skills_locked: false))

          expect(found.map { |one| one['command'] }).to eq [ 'commit featskills' ]
        end
      end

      # Each to_assign key chargen opens, and the kind of row that reports it while it's open.
      CG_TODO_OPEN_KEYS = [
        [ { 'open skills' => [ 'open' ] }, 'skills', 'skill/set free=<skill>' ],
        [ { 'bg skill choice' => { 'selected' => 'open' } }, 'skills', 'skill/set bgchoice=<skill>' ],
        [ { 'class skill choice' => { 'selected' => 'open' } }, 'skills', 'skill/set classchoice=<skill>' ],
        [ { 'specialty skill choice' => { 'selected' => 'open' } }, 'skills', 'skill/set specialtychoice=<skill>' ],
        [ { 'open languages' => [ 'Silya', 'open' ] }, 'languages', 'lang/set <language>' ],
        [ { 'feats' => { 'ancestry' => [ 'open' ] } }, 'feats', 'cg/feat ancestry=<feat>' ],
        [ { 'feats' => { 'charclass' => [ 'open' ] } }, 'feats', 'cg/feat charclass=<feat>' ],
        [ { 'feats' => { 'general' => [ 'open' ] } }, 'feats', 'cg/feat general=<feat>' ],
        [ { 'feats' => { 'skill' => [ 'open' ] } }, 'feats', 'cg/feat skill=<feat>' ],
        [ { 'feat choice' => { 'Voice of Nature' => [ 'open' ] } }, 'feat_choice', 'cg/option Voice of Nature=<option>' ],
        [ { 'divine font' => [ 'heal', 'harm' ] }, 'divine_font', 'cg/font <font>' ],
        [ { 'repertoire' => { '1' => [ 'Fear', 'open' ] } }, 'repertoire', 'addspell druid/<rank> = <spell>' ],
        [ { 'spellbook' => { 'cantrip' => [ 'open' ] } }, 'spellbook', 'addspell druid/<rank> = <spell>' ]
      ].freeze

      CG_TODO_OPEN_KEYS.each do |(to_assign, kind, command)|
        it "should report #{to_assign.keys.first} as #{kind}, finished with #{command}" do
          found = Chargen::Outstanding.items(char_with(to_assign: to_assign))

          expect(found.map { |one| one['kind'] }).to eq [ kind ]
          expect(found.first['command']).to eq command
        end
      end

      it "should owe nothing for keys whose picks are made" do
        to_assign = { 'open skills' => [ 'Medicine' ], 'open languages' => [ 'Silya' ], 'feats' => { 'ancestry' => [ 'Nimble Sil' ] },
                      'feat choice' => { 'Voice of Nature' => [ 'Animal Empathy' ] }, 'bg skill choice' => { 'selected' => 'Lore' },
                      'repertoire' => { '1' => [ 'Fear' ] } }

        expect(Chargen::Outstanding.none?(char_with(to_assign: to_assign))).to be true
      end

      describe "boosts" do
        it "should name each source with a boost still open" do
          boosts = CG_TODO_FINISHED_BOOSTS.merge('background' => [ [ 'Intelligence', 'Wisdom' ], 'Constitution' ], 'free' => [ 'Wisdom', 'open' ])
          found = Chargen::Outstanding.items(char_with(boosts: boosts))

          expect(found.map { |one| one['args']['category'] }).to eq [ 'background', 'free' ]
          expect(found.map { |one| one['command'] }).to eq [ 'boost/set background=<attribute>', 'boost/set free=<attribute>' ]
        end

        it "should offer the key attribute's options when the class boost is open" do
          found = Chargen::Outstanding.items(char_with(boosts: CG_TODO_FINISHED_BOOSTS.merge('charclass' => [ [ 'Strength', 'Dexterity' ] ])))

          expect(found.first['key']).to eq 'pf2e.cg_todo_key_attribute'
          expect(found.first['args']['options']).to eq 'Dexterity or Strength'
        end

        it "should report a score above +4" do
          found = Chargen::Outstanding.items(char_with(scores: { 'Wisdom' => 20, 'Strength' => 10 }))

          expect(found.map { |one| [ one['kind'], one['args']['score'] ] }).to eq [ [ 'score_too_high', 'Wisdom' ] ]
        end
      end

      describe "a familiar and an animal companion" do
        it "should block until the familiar's details are set" do
          allow(Familiar).to receive(:unfinished).and_return([ 'name', 'form' ])

          found = Chargen::Outstanding.items(char_with)

          expect(found.map { |one| one['kind'] }).to eq [ 'familiar' ]
          expect(found.first['args']['missing']).to eq 'pf2e.familiar_field_name and pf2e.familiar_field_form'
          expect(Chargen::Outstanding.none?(char_with)).to be false
        end

        it "should call a plain pet a pet" do
          allow(Familiar).to receive(:unfinished).and_return([ 'pet_abilities' ])
          allow(Familiar::Choices).to receive(:plain_pet?).and_return(true)

          expect(Chargen::Outstanding.items(char_with).first['key']).to eq 'pf2e.cg_todo_pet'
        end

        it "should block until the companion has a name" do
          allow(Companion).to receive(:unfinished_name?).and_return(true)

          expect(kinds(char_with)).to eq [ 'companion' ]
          expect(Chargen::Outstanding.items(char_with).first['command']).to eq 'companion/name <name>'
        end
      end

      describe "how a command is shown" do
        let(:char) { char_with(to_assign: { 'open languages' => [ 'open' ] }) }

        it "should be cyan on a screen" do
          expect(Chargen::Outstanding.lines(char, :screen)).to eq [ "pf2e.cg_todo_languages command='%xclang/set <language>%xn'" ]
        end

        it "should be white inside a red failure" do
          expect(Chargen::Outstanding.lines(char, :failure)).to eq [ "pf2e.cg_todo_languages command='%xwlang/set <language>%xn%xr'" ]
        end

        it "should be plain for the web" do
          expect(Chargen::Outstanding.lines(char, :plain)).to eq [ "pf2e.cg_todo_languages command='lang/set <language>'" ]
        end
      end

      describe "its readers" do
        it "should make the old checks agree with it" do
          char = char_with(to_assign: { 'open skills' => [ 'open' ], 'open languages' => [ 'open' ], 'feats' => { 'skill' => [ 'open' ] } },
                           boosts: CG_TODO_FINISHED_BOOSTS.merge('free' => [ 'open' ]))

          expect(Pf2eSkills.skills_messages(char).size).to eq 1
          expect(Pf2eSkills.language_messages(char).size).to eq 1
          expect(Pf2e.feat_messages(char).size).to eq 1
          expect(Pf2eAbilities.abilities_messages(char).size).to eq 1
          expect(Pf2e.sheet_complete?(char)).to be false
        end

        it "should leave the old checks with nothing to say for a finished sheet" do
          char = char_with

          expect(Pf2eSkills.skills_messages(char)).to be_nil
          expect(Pf2eSkills.language_messages(char)).to be_nil
          expect(Pf2e.feat_messages(char)).to be_nil
          expect(Pf2eAbilities.abilities_messages(char)).to be_nil
          expect(Pf2e.sheet_complete?(char)).to be true
        end
      end

      describe "the submit refusal" do
        before(:each) { allow(Pf2e).to receive(:is_enabled?).and_return(true) }

        it "should list what's left, each with its command, in a red failure" do
          char = char_with(to_assign: { 'feats' => { 'ancestry' => [ 'open' ] } })
          allow(char).to receive(:is_admin?).and_return(false)

          refusal = Pf2e.submit_refusal(char)

          expect(refusal).to start_with 'pf2e.cg_submit_unfinished'
          expect(refusal).to include "%Tpf2e.cg_todo_feat command='%xwcg/feat ancestry=<feat>%xn%xr' type=ancestry"
        end

        it "should point the portal to the review page's list" do
          char = char_with(to_assign: { 'feats' => { 'ancestry' => [ 'open' ] } })
          allow(char).to receive(:is_admin?).and_return(false)

          expect(Pf2e.submit_refusal(char, web: true)).to eq 'pf2e.cg_submit_unfinished_web'
        end

        it "should let a finished sheet, or an admin with no sheet, through" do
          finished = char_with
          allow(finished).to receive(:is_admin?).and_return(false)
          admin = char_with(checkpoint: 'start', baseinfo_locked: false)
          allow(admin).to receive(:is_admin?).and_return(true)

          expect(Pf2e.submit_refusal(finished)).to be_nil
          expect(Pf2e.submit_refusal(admin)).to be_nil
        end
      end
    end
  end
end
