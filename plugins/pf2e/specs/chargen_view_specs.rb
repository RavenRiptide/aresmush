require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The step the chargen tab shows, and the box each open choice goes in.
    describe ChargenView do

      describe "step" do
        it "should be basic information until the basic information is committed" do
          expect(ChargenView.step(false, 'start', false)).to eq 'info'
          expect(ChargenView.step(true, 'start', false)).to eq 'info'
          expect(ChargenView.step(true, nil, false)).to eq 'info'
        end

        it "should follow each commit" do
          expect(ChargenView.step(true, 'info', false)).to eq 'attributes'
          expect(ChargenView.step(true, 'abilities', false)).to eq 'skills'
        end

        it "should be feats until nothing is left, and then done" do
          expect(ChargenView.step(true, 'skills', false)).to eq 'feats'
          expect(ChargenView.step(true, 'skills', true)).to eq 'done'
        end
      end

      describe "sections" do
        def found(kind, step, line)
          { 'kind' => kind, 'step' => step, 'line' => line }
        end

        it "should put each open choice in its box" do
          items = [ found('skills', 'skills', 'skill line'), found('languages', 'skills', 'language line'),
                    found('repertoire', 'feats', 'spell line'), found('innate', 'feats', 'innate line') ]

          result = ChargenView.sections(items, 'skills')

          expect(result[:open]).to eq({ 'skills' => [ 'skill line' ], 'languages' => [ 'language line' ],
                                        'magic' => [ 'spell line', 'innate line' ] })
        end

        it "should leave the step's commit for what's left in the step" do
          items = [ found('skills', 'skills', 'skill line'), found('stage', nil, 'commit line') ]

          expect(ChargenView.sections(items, 'skills')[:left]).to eq [ 'commit line' ]
        end

        it "should add a choice an earlier step left open again" do
          items = [ found('skills', 'skills', 'reopened skill'), found('feats', 'feats', 'feat line'),
                    found('stage', nil, 'commit featskills') ]

          result = ChargenView.sections(items, 'feats')

          expect(result[:left]).to eq [ 'reopened skill', 'commit featskills' ]
          expect(result[:open]['feats']).to eq [ 'feat line' ]
        end

        it "should have a box for every kind of open choice but the commit" do
          expect(Chargen::Outstanding::KINDS - ChargenView::SECTIONS.keys).to eq [ 'stage' ]
        end
      end

      describe "ranked" do
        it "should list chosen spells by rank, leaving out open picks" do
          rows = ChargenView.ranked('1' => [ 'Sleep', 'open' ], 'cantrip' => [ 'Shield', 'Light' ], '2' => [ 'open' ])

          expect(rows.map { |row| row[:spells].map { |spell| spell[:name] } }).to eq [ [ 'Light', 'Shield' ], [ 'Sleep' ] ]
          expect(rows.first[:rank]).to eq 'Cantrips'
        end

        it "should read a list kept by class" do
          rows = ChargenView.ranked('Wizard' => { 'cantrip' => [ 'Shield' ] })

          expect(rows.map { |row| row[:spells].map { |spell| spell[:name] } }).to eq [ [ 'Shield' ] ]
        end
      end
    end
  end
end
