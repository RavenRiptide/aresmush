require "plugin_test_loader"

module AresMUSH
  module Profile

    describe CustomCharFields do
      before do
        @player = double("player", name: "me@example.com")
        @char = double("char", player: @player)
        allow(AltTracker).to receive(:get_altlist_by_object).with(@player) { [ "Alpha", "Beta" ] }
        allow(Website).to receive(:format_markdown_for_html) { |text| text }
        allow(Global).to receive(:read_config).and_call_original
        allow(Global).to receive(:read_config).with("chargen", "registration_blurb") { "Register your alts." }
        # The Pathfinder 2e flags have their own spec (profile_sheet_specs.rb); these characters have no sheet.
        allow(Pf2e::ProfileSheet).to receive(:flags).and_return(nil)
      end

      it "gives the Edit page the familiar's picture fields only for a character with a familiar" do
        char = double("char", looking_for_rp_announce: "on")
        allow(Pf2e::Companion::Picture).to receive(:edit_fields).with(char).and_return(nil)
        allow(Pf2e::FamiliarPicture).to receive(:edit_fields).with(char).and_return(nil)
        expect(CustomCharFields.get_fields_for_editing(char, char)).to eq({ looking_for_rp_announce: true })

        allow(Pf2e::FamiliarPicture).to receive(:edit_fields).with(char).and_return({ name: 'Smudge', pet: false, image: nil })
        expect(CustomCharFields.get_fields_for_editing(char, char)[:pf2_familiar]).to eq({ name: 'Smudge', pet: false, image: nil })
      end

      it "gives the Edit page the companion's picture fields only for a character with a companion" do
        char = double("char", looking_for_rp_announce: "on")
        allow(Pf2e::FamiliarPicture).to receive(:edit_fields).with(char).and_return(nil)
        allow(Pf2e::Companion::Picture).to receive(:edit_fields).with(char).and_return(nil)
        expect(CustomCharFields.get_fields_for_editing(char, char)).to eq({ looking_for_rp_announce: true })

        allow(Pf2e::Companion::Picture).to receive(:edit_fields).with(char).and_return({ name: 'Ash', image: nil })
        expect(CustomCharFields.get_fields_for_editing(char, char)[:pf2_companion]).to eq({ name: 'Ash', image: nil })
      end

      it "adds the Pathfinder 2e flags when the character has a sheet to show" do
        allow(Pf2e::ProfileSheet).to receive(:flags).and_return({ sheet: true })

        expect(CustomCharFields.get_fields_for_viewing(@char, nil)).to eq({ pf2: { sheet: true } })
      end

      def viewer(player: nil, staff: false)
        v = double("viewer", player: player)
        allow(v).to receive(:has_permission?).with("manage_alts") { staff }
        v
      end

      it "shows registration to another alt of the same player" do
        fields = CustomCharFields.get_fields_for_viewing(@char, viewer(player: @player))
        expect(fields[:show_registration]).to eq true
        expect(fields[:registration_blurb]).to eq "Register your alts."
      end

      it "shows registration to alt-tracker staff" do
        fields = CustomCharFields.get_fields_for_viewing(@char, viewer(player: double("other"), staff: true))
        expect(fields[:show_registration]).to eq true
      end

      it "hides registration from another player" do
        fields = CustomCharFields.get_fields_for_viewing(@char, viewer(player: double("other")))
        expect(fields).to eq({})
      end

      it "hides registration from an unregistered viewer" do
        fields = CustomCharFields.get_fields_for_viewing(@char, viewer(player: nil))
        expect(fields).to eq({})
      end

      it "hides registration from a viewer who is not logged in" do
        expect(CustomCharFields.get_fields_for_viewing(@char, nil)).to eq({})
      end

      it "draws the tab for an unregistered character's own player" do
        unregistered = double("char", player: nil)
        fields = CustomCharFields.get_fields_for_viewing(unregistered, unregistered)
        expect(fields[:show_registration]).to eq true
      end

      it "gives chargen the registration intro" do
        expect(CustomCharFields.get_fields_for_chargen(@char)).to eq({ registration_blurb: "Register your alts." })
      end
    end

  end
end
