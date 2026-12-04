require "plugin_test_loader"
require_relative "support/feat_matrix"

module AresMUSH
  module Pf2e

    # The pieces of step 4's option lists that need no database: which gates a feat fails, which companion
    # types are shown unavailable rather than left out, and the tab's words.
    describe "chargen option lists" do
      include FeatMatrix

      def feat_config
        {
          'Human Knack' => { 'feat_type' => [ 'Ancestry' ], 'assoc_ancestry' => [ 'Human' ], 'prereq' => { 'level' => 1 } },
          'Khazad Knack' => { 'feat_type' => [ 'Ancestry' ], 'assoc_ancestry' => [ 'Khazad' ], 'prereq' => { 'level' => 1 } },
          'Human Later' => { 'feat_type' => [ 'Ancestry' ], 'assoc_ancestry' => [ 'Human' ], 'prereq' => { 'level' => 5 } },
          'Strong Human' => { 'feat_type' => [ 'Ancestry' ], 'assoc_ancestry' => [ 'Human' ],
                              'prereq' => { 'level' => 1, 'ability' => [ 'Strength/16' ] } },
          'Wizardly' => { 'feat_type' => [ 'Charclass' ], 'assoc_charclass' => [ 'Wizard' ], 'prereq' => { 'level' => 1 } }
        }
      end

      before(:each) do
        allow(Global).to receive(:read_config).and_call_original
        allow(Global).to receive(:read_config).with('pf2e_feats').and_return(feat_config)
        allow(Global).to receive(:read_config).with('pf2e', 'prof_progression')
          .and_return(%w(untrained trained expert master legendary))
        matrix_focus([])
        allow(Global).to receive(:read_config).with('pf2e_class', 'Fighter', 'HP').and_return(10)
      end

      def blocks(feat, char = matrix_char)
        Pf2e.feat_blocks(char, feat, feat_config[feat])
      end

      describe "the gates a feat fails" do
        it "should name none for a feat the character can take" do
          expect(blocks('Human Knack')).to eq []
          expect(Pf2e.can_take_feat_details?(matrix_char, 'Human Knack', feat_config['Human Knack'])).to be true
        end

        it "should name another ancestry's feat by its ancestry" do
          expect(blocks('Khazad Knack')).to eq [ 'ancestry' ]
        end

        it "should name another class's feat by its class" do
          expect(blocks('Wizardly')).to eq [ 'charclass' ]
        end

        it "should name an unmet prerequisite, a level included" do
          expect(blocks('Strong Human')).to eq [ 'prerequisites' ]
          expect(blocks('Human Later')).to eq [ 'prerequisites' ]
        end

        it "should agree with the eligibility check" do
          feat_config.each_key do |feat|
            expect(blocks(feat).empty?).to eq(Pf2e.can_take_feat_details?(matrix_char, feat, feat_config[feat])), feat
          end
        end
      end

      describe "companion types" do
        def catalogue
          { 'types' => {
              'Wolf' => {},
              'Horse' => { 'mount' => true, 'sizes' => [ 'Medium', 'Large' ] },
              'Arboreal Sapling' => { 'rarity' => 'uncommon', 'access' => { 'specialize' => 'leaf' } },
              'Riding Drake' => { 'rarity' => 'uncommon', 'mount' => true }
          } }
        end

        it "should show an uncommon type the character lacks access to, with that access" do
          locked = Companion.locked_type_labels(catalogue, :allowed => ->(_access) { false })

          expect(locked).to eq [ [ 'Arboreal Sapling', { 'specialize' => 'leaf' } ] ]
        end

        it "should never show an uncommon type nothing gives access to" do
          locked = Companion.locked_type_labels(catalogue, :allowed => ->(_access) { false })

          expect(locked.map(&:first)).to_not include 'Riding Drake'
          expect(Companion.type_labels(catalogue)).to_not include 'Riding Drake'
        end

        it "should show nothing as locked once the access is met, when the type is offered instead" do
          allowed = ->(_access) { true }

          expect(Companion.locked_type_labels(catalogue, :allowed => allowed)).to eq []
          expect(Companion.type_labels(catalogue, :allowed => allowed)).to include 'Arboreal Sapling'
        end

        it "should leave out every type but a mount for a mount-only feat" do
          locked = Companion.locked_type_labels(catalogue, :mount_only => true, :allowed => ->(_access) { false })

          expect(locked).to eq []
        end
      end

      describe "the words" do
        def locale
          @locale ||= YAML.load_file('plugins/pf2e/locales/locale_en.yml')['en']['pf2e']
        end

        it "should have every web wording step 4 uses" do
          ChargenControls::FEAT_WORDS.each { |key| expect(locale).to have_key(key.sub('pf2e.', '')), key }
        end

        it "should have a step 4 line for each kind of open choice it words" do
          %w(feat feat_choice commit_featskills).each { |kind| expect(locale).to have_key("cg_web_left_#{kind}"), kind }
        end

        it "should head each kind of feat slot" do
          %w(ancestry charclass skill general).each do |type|
            expect(ChargenControls.feat_heading(type)).to match(/\AChoose an? [A-Z]\w+ Feat\z/), type
          end
        end
      end
    end
  end
end
