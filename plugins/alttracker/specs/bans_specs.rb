require "plugin_test_loader"

module AresMUSH
  module AltTracker

    class AltCaptureClient
      attr_reader :successes, :failures, :oocs, :emits

      def initialize; clear; end
      def logged_in?; true; end
      def screen_reader; false; end
      def char; nil; end
      def width; 80; end
      def emit_success(msg); @successes << msg.to_s; end
      def emit_failure(msg); @failures << msg.to_s; end
      def emit_ooc(msg); @oocs << msg.to_s; end
      def emit(msg); @emits << msg.to_s; end
      def clear; @successes = []; @failures = []; @oocs = []; @emits = []; end
    end

    # The stock `ban` extended to the email registration, `ban/remove`'s note, `alt/unban`, `alt/unregister`, the
    # retired commands, `email`'s duplicate check, the unapprove warning, and deleting a player.
    describe "alt registration and bans", :dbtest => true do
      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        # Notifications and booting go through the game's background threads, which a spec doesn't run; the job
        # records themselves are real.
        allow(Login).to receive(:notify)
        allow(Login).to receive(:emit_ooc_if_logged_in)
        allow(Login).to receive(:boot_char)
        allow(Jobs).to receive(:notify)

        @tag = rand(1000000)
        @sites_before = (Game.master.banned_sites || {}).dup
        @jobs_before = Job.all.map { |j| j.id }

        @staff = Character.create(:name => "Staff#{@tag}")
        Roles.add_role(@staff, 'admin')
        @staff = Character[@staff.id]

        @player = Player.create(:name => "vael#{@tag}@example.com", :codeword => "stormglass")
        @vael = Character.create(:name => "Vael#{@tag}", :player => @player, :last_ip => "10.1.#{@tag % 250}.1")
        @osk = Character.create(:name => "Osk#{@tag}", :player => @player, :last_ip => "10.2.#{@tag % 250}.2")
        Roles.add_role(@vael, 'approved')
        Roles.add_role(@osk, 'approved')

        @other_player = Player.create(:name => "teryth#{@tag}@example.com", :codeword => "lanternfish")
        @teryth = Character.create(:name => "Teryth#{@tag}", :player => @other_player, :last_ip => "10.3.#{@tag % 250}.3")

        @client = AltCaptureClient.new
        @extra = []
      end

      after(:each) do
        Game.master.update(banned_sites: @sites_before)
        Job.all.select { |j| !@jobs_before.include?(j.id) }.each { |j| j.delete }
        @extra.each { |m| m.delete if m }
        [ @vael, @osk, @teryth, @staff ].each { |c| Character[c.id].delete if c && Character[c.id] }
        [ @player, @other_player ].each { |p| Player[p.id].delete if p && Player[p.id] }
      end

      # Runs the command class the block gives, through its checks, as `enactor`.
      def run(text, enactor)
        @client.clear
        yield.new(@client, Command.new(text), Character[enactor.id]).on_command
      end

      def player(p)
        Player[p.id]
      end

      describe "ban" do
        it "should cover a registered alt that has no handle" do
          expect(Login).to receive(:set_random_password).with(have_attributes(id: @vael.id)).and_call_original
          expect(Login).to receive(:set_random_password).with(have_attributes(id: @osk.id)).and_call_original

          Login.ban_player(@staff, @vael, "Harassment")
        end

        it "should block every alt's last IP, and nobody else's" do
          Login.ban_player(@staff, @vael, "Harassment")

          sites = Game.master.banned_sites
          expect(sites.keys).to include(@vael.last_ip, @osk.last_ip)
          expect(sites.keys).not_to include(@teryth.last_ip)
        end

        it "should boot every other alt" do
          expect(Login).to receive(:boot_char).with(anything, have_attributes(id: @vael.id), anything)
          expect(Login).to receive(:boot_char).with(anything, have_attributes(id: @osk.id), anything)

          Login.ban_player(@staff, @vael, "Harassment")
        end

        it "should leave the characters approved and registered" do
          Login.ban_player(@staff, @vael, "Harassment")

          expect(Character[@vael.id].is_approved?).to eq true
          expect(Character[@osk.id].is_approved?).to eq true
          expect(Character[@osk.id].player).to eq @player
        end

        it "should ban the email and record who, when, why, which characters, which sites, and the job" do
          Login.ban_player(@staff, @vael, "Harassment")

          banned = player(@player)
          expect(banned.banned).to eq "Harassment"
          entry = banned.current_ban
          expect(entry['by']).to eq @staff.name
          expect(entry['reason']).to eq "Harassment"
          expect(entry['alts']).to eq [ @osk.name, @vael.name ].sort
          expect(entry['sites']).to contain_exactly(@vael.last_ip, @osk.last_ip)
          expect(entry['at']).to be_within(60).of(Time.now.to_i)

          job = Job[entry['job']]
          expect(job).not_to be_nil
          expect(job.description).to include(@osk.name)
          expect(job.description).to include(@osk.last_ip)
        end

        it "should leave another player's registration alone" do
          Login.ban_player(@staff, @vael, "Harassment")

          expect(player(@other_player).banned).to be_nil
        end

        it "should stop the banned email registering a new character" do
          Login.ban_player(@staff, @vael, "Harassment")
          newcomer = Character.create(:name => "Newcomer#{@tag}")
          @extra << newcomer

          run("register #{@player.name}=stormglass", newcomer) { RegisterPlayerCmd }

          expect(@client.failures.join).to include(t('alttracker.player_banned'))
          expect(Character[newcomer.id].player).to be_nil
        end
      end

      describe "ban/remove" do
        it "should name the ban, who made it and when, and the sites it still blocks" do
          Login.ban_player(@staff, @vael, "Harassment")
          Login.remove_site_ban(@staff, @osk.last_ip)
          date = Web.date(@staff, player(@player).current_ban['at'])

          expect(Bans.site_removed_note(@osk.last_ip, @staff)).to eq t('alttracker.ban_remove_note', :site => @osk.last_ip,
            :by => @staff.name, :email => @player.name, :date => date, :sites => @vael.last_ip)
        end

        it "should say so when the ban has no other sites left" do
          Login.ban_player(@staff, @vael, "Harassment")
          Login.remove_site_ban(@staff, @vael.last_ip)
          Login.remove_site_ban(@staff, @osk.last_ip)
          date = Web.date(@staff, player(@player).current_ban['at'])

          expect(Bans.site_removed_note(@osk.last_ip, @staff)).to eq t('alttracker.ban_remove_note_no_sites', :site => @osk.last_ip,
            :by => @staff.name, :email => @player.name, :date => date)
        end

        it "should give the general note for any other site" do
          expect(Bans.site_removed_note("192.0.2.99")).to eq t('alttracker.ban_remove_general_note')
        end
      end

      describe "alt/unban" do
        it "should lift the email ban, unblock the ban's sites, and mark the record lifted" do
          Login.ban_player(@staff, @vael, "Harassment")

          run("alt/unban #{@player.name}", @staff) { UnbanPlayerCmd }

          lifted = player(@player)
          expect(lifted.banned).to be_nil
          expect(lifted.current_ban).to be_nil
          expect(lifted.ban_history.last['lifted_by']).to eq @staff.name
          expect(Game.master.banned_sites.keys).not_to include(@vael.last_ip, @osk.last_ip)
          expect(@client.oocs.join).to include(t('alttracker.unban_passwords'))
        end

        it "should keep a site that another ban also blocks" do
          shared = @osk.last_ip
          @teryth.update(last_ip: shared)
          Login.ban_player(@staff, @teryth, "Spam")
          Login.ban_player(@staff, @vael, "Harassment")

          run("alt/unban #{@player.name}", @staff) { UnbanPlayerCmd }

          expect(Game.master.banned_sites.keys).to include(shared)
          expect(player(@other_player).banned).to eq "Spam"
        end

        it "should find the ban by a former character's name" do
          Login.ban_player(@staff, @vael, "Harassment")
          old_name = @osk.name
          Character[@osk.id].delete
          @osk = nil

          run("alt/unban #{old_name}", @staff) { UnbanPlayerCmd }

          expect(player(@player).banned).to be_nil
        end

        it "should refuse anyone who isn't an admin" do
          Login.ban_player(@staff, @vael, "Harassment")

          run("alt/unban #{@player.name}", @teryth) { UnbanPlayerCmd }

          expect(player(@player).banned).to eq "Harassment"
        end
      end

      describe "alts" do
        it "should show a banned player's history to staff searching by a former name" do
          Login.ban_player(@staff, @vael, "Harassment")

          run("alts #{@osk.name}", @staff) { ViewAltsCmd }

          expect(@client.emits.join).to include("Harassment")
          expect(@client.emits.join).to include(@osk.name)
        end
      end

      describe "alt/unregister" do
        it "should unregister the character and leave it approved" do
          run("alt/unregister #{@osk.name}", @staff) { UnregisterAltCmd }

          expect(Character[@osk.id].player).to be_nil
          expect(Character[@osk.id].is_approved?).to eq true
          expect(@client.successes.join).to eq t('alttracker.alt_unregistered', :name => @osk.name)
        end
      end

      describe "the retired commands" do
        it "should point alt/remove at its replacements and change nothing" do
          run("alt/remove #{@osk.name}", @staff) { RetiredAltCmd }

          expect(@client.failures.join).to eq t('alttracker.alt_remove_retired')
          expect(Character[@osk.id].player).to eq @player
        end

        it "should point alt/ban at ban and change nothing" do
          run("alt/ban #{@osk.name}=Harassment", @staff) { RetiredAltCmd }

          expect(@client.failures.join).to eq t('alttracker.alt_ban_retired')
          expect(player(@player).banned).to be_nil
        end
      end

      describe "email" do
        it "should refuse an address another player has, whatever its case" do
          run("email #{@other_player.name.upcase}", @vael) { ChangeEmailCmd }

          expect(@client.failures.join).to eq t('alttracker.email_taken', :email => @other_player.name.upcase)
          expect(player(@player).name).to eq @player.name
        end

        it "should let a player change the case of their own address" do
          run("email #{@player.name.upcase}", @vael) { ChangeEmailCmd }

          expect(player(@player).name).to eq @player.name.upcase
        end
      end

      describe "app/unapprove" do
        before(:each) do
          allow(Chargen).to receive(:can_approve?).and_return(true)
        end

        it "should unapprove a character who hasn't played" do
          run("app/unapprove #{@osk.name}", @staff) { Chargen::AppUnapproveCmd }

          expect(Character[@osk.id].is_approved?).to eq false
        end

        it "should warn instead of unapproving a character with scenes and encounters" do
          scene = Scene.create(:owner => @staff, :temp_room => true)
          scene.participants.add(@osk)
          encounter = PF2Encounter.create(:organizer => @staff.name, :is_active => false)
          encounter.characters.add(@osk)
          @extra.push(scene, encounter)

          run("app/unapprove #{@osk.name}", @staff) { Chargen::AppUnapproveCmd }

          played = [ t('alttracker.played_one_scene', :count => 1), t('alttracker.played_one_encounter', :count => 1) ].join(t('alttracker.played_and'))
          expect(@client.failures.join).to eq t('alttracker.unapprove_warning', :name => @osk.name, :played => played)
          expect(Character[@osk.id].is_approved?).to eq true
        end

        it "should unapprove a character with scenes when staff confirm" do
          scene = Scene.create(:owner => @osk, :temp_room => true)
          @extra << scene

          run("app/unapprove #{@osk.name}=confirm", @staff) { Chargen::AppUnapproveCmd }

          expect(Character[@osk.id].is_approved?).to eq false
        end
      end

      describe "deleting a player" do
        it "should unregister the player's characters instead of raising" do
          expect { player(@player).delete }.not_to raise_error

          expect(Character[@vael.id].player).to be_nil
          @player = nil
        end
      end
    end
  end
end
