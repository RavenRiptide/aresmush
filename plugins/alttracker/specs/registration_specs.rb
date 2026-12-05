require "plugin_test_loader"

module AresMUSH
  module AltTracker

    class RegistrationCaptureClient
      attr_reader :successes, :failures

      def initialize; clear; end
      def logged_in?; true; end
      def screen_reader; false; end
      def char; nil; end
      def width; 80; end
      def emit(msg); end
      def emit_ooc(msg); end
      def emit_success(msg); @successes << msg.to_s; end
      def emit_failure(msg); @failures << msg.to_s; end
      def clear; @successes = []; @failures = []; end
    end

    # The registration logic the commands and the portal share, and the portal's requests: the Alt Registration tabs,
    # Alt Lookup, Lift Ban, and the Banned page's note.
    describe "alt registration on the web", :dbtest => true do
      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        # Notifications and booting go through the game's background threads, which a spec doesn't run.
        allow(Login).to receive(:notify)
        allow(Login).to receive(:emit_ooc_if_logged_in)
        allow(Login).to receive(:boot_char)
        allow(Jobs).to receive(:notify)
        allow(Website).to receive(:check_login).and_return(nil)

        @tag = rand(1000000)
        @sites_before = (Game.master.banned_sites || {}).dup
        @jobs_before = Job.all.map { |j| j.id }

        @admin = Character.create(:name => "Admin#{@tag}")
        Roles.add_role(@admin, 'admin')
        @admin = Character[@admin.id]

        @player = Player.create(:name => "teryth#{@tag}@example.com", :codeword => "lanternfish")
        @corlana = Character.create(:name => "Corlana#{@tag}", :player => @player, :last_ip => "10.4.#{@tag % 250}.1")
        @teryth = Character.create(:name => "Teryth#{@tag}", :player => @player, :last_ip => "10.5.#{@tag % 250}.2")
        Roles.add_role(@corlana, 'approved')
        Roles.add_role(@teryth, 'approved')

        @other_player = Player.create(:name => "vael#{@tag}@example.com", :codeword => "stormglass")
        @vael = Character.create(:name => "Vael#{@tag}", :player => @other_player)

        @newbie = Character.create(:name => "Newbie#{@tag}")
        @stranger = Character.create(:name => "Stranger#{@tag}")
        @extra_players = []
      end

      after(:each) do
        Game.master.update(banned_sites: @sites_before)
        Job.all.select { |j| !@jobs_before.include?(j.id) }.each { |j| j.delete }
        [ @corlana, @teryth, @vael, @newbie, @stranger, @admin ].each { |c| Character[c.id].delete if c && Character[c.id] }
        players = [ @player, @other_player ] + @extra_players
        Player.all.select { |p| p.name.to_s.include?(@tag.to_s) }.each { |p| players << p }
        players.uniq.each { |p| Player[p.id].delete if p && Player[p.id] }
      end

      def char(c)
        Character[c.id]
      end

      def request(enactor, args)
        double(:args => args, :enactor => enactor ? char(enactor) : nil, :log_request => nil)
      end

      def handle(klass, enactor, args = {})
        klass.new.handle(request(enactor, args))
      end

      describe Registration do
        describe "register" do
          it "should start a registration with an email nobody has registered" do
            result = Registration.register(char(@newbie), "newbie#{@tag}@example.com", "word")
            expect(result[:message]).to eq t('alttracker.register_ok', :name => @newbie.name, :email => "newbie#{@tag}@example.com")
            expect(char(@newbie).player.codeword).to eq "word"
          end

          it "should join a registration by email with its code word" do
            result = Registration.register(char(@newbie), @player.name, "lanternfish")
            expect(result[:error]).to be_nil
            expect(char(@newbie).player).to eq @player
          end

          it "should join a registration by another character's name with its code word" do
            result = Registration.register(char(@newbie), @corlana.name, "lanternfish")
            expect(result[:error]).to be_nil
            expect(char(@newbie).player).to eq @player
          end

          it "should say an email is already registered when the code word doesn't match" do
            result = Registration.register(char(@newbie), @player.name, "Lanternfish")
            expect(result[:error]).to eq t('alttracker.email_already_registered', :email => @player.name)
            expect(char(@newbie).player).to be_nil
          end

          it "should say the code word doesn't match when joining by name" do
            result = Registration.register(char(@newbie), @corlana.name, "wrong")
            expect(result[:error]).to eq t('alttracker.invalid_codeword')
          end

          it "should ask for an email when the character named isn't registered" do
            result = Registration.register(char(@newbie), @stranger.name, "word")
            expect(result[:error]).to eq t('alttracker.must_use_email')
          end

          it "should refuse to join a banned player" do
            @player.update(banned: "Harassment")
            result = Registration.register(char(@newbie), @player.name, "lanternfish")
            expect(result[:error]).to eq t('alttracker.player_banned')
          end

          it "should move a registered character to another registration" do
            result = Registration.register(char(@teryth), @vael.name, "stormglass")
            expect(result[:error]).to be_nil
            expect(char(@teryth).player).to eq @other_player
            expect(char(@corlana).player).to eq @player
          end

          it "should ask for what's missing" do
            expect(Registration.register(char(@newbie), " ", "word")[:error]).to eq t('alttracker.missing_target')
            expect(Registration.register(char(@newbie), @player.name, "")[:error]).to eq t('alttracker.missing_codeword')
          end
        end

        describe "change_email" do
          it "should change the email" do
            result = Registration.change_email(char(@teryth), "new#{@tag}@example.com")
            expect(result[:message]).to eq t('alttracker.email_ok', :email => "new#{@tag}@example.com")
            expect(Player[@player.id].name).to eq "new#{@tag}@example.com"
          end

          it "should refuse an address another player has, whatever its letter case" do
            result = Registration.change_email(char(@teryth), @other_player.name.upcase)
            expect(result[:error]).to eq t('alttracker.email_taken', :email => @other_player.name.upcase)
            expect(Player[@player.id].name).to eq @player.name
          end

          it "should allow the player's own address in another letter case" do
            expect(Registration.change_email(char(@teryth), @player.name.upcase)[:error]).to be_nil
          end

          it "should refuse an invalid address before anything else" do
            expect(Registration.change_email(char(@newbie), "nope")[:error]).to eq t('alttracker.invalid_email')
          end

          it "should refuse an unregistered character" do
            result = Registration.change_email(char(@newbie), "x#{@tag}@example.com")
            expect(result[:error]).to eq t('alttracker.not_registered', :name => @newbie.name)
          end
        end

        describe "change_codeword" do
          it "should change the code word" do
            expect(Registration.change_codeword(char(@teryth), "newword")[:message]).to eq t('alttracker.codeword_ok')
            expect(Player[@player.id].codeword).to eq "newword"
          end

          it "should refuse a blank code word and an unregistered character" do
            expect(Registration.change_codeword(char(@teryth), " ")[:error]).to eq t('alttracker.missing_codeword')
            expect(Registration.change_codeword(char(@newbie), "x")[:error]).to eq t('alttracker.not_registered', :name => @newbie.name)
          end
        end

        describe "add_alt" do
          it "should register a character to another character's registration" do
            result = Registration.add_alt(@newbie.name, @corlana.name)
            expect(result[:message]).to eq t('alttracker.alt_manual_add', :newname => @newbie.name, :alt => @corlana.name)
            expect(char(@newbie).player).to eq @player
          end

          it "should refuse a missing, unregistered, or banned character" do
            expect(Registration.add_alt(@newbie.name, "")[:error]).to eq t('alttracker.missing_existing')
            expect(Registration.add_alt(@newbie.name, "Nobody#{@tag}")[:error]).to eq t('alttracker.one_does_not_exist', :new => @newbie.name, :existing => "Nobody#{@tag}")
            expect(Registration.add_alt(@newbie.name, @stranger.name)[:error]).to eq t('alttracker.not_registered', :name => @stranger.name)
            @player.update(banned: "Harassment")
            expect(Registration.add_alt(@newbie.name, @corlana.name)[:error]).to eq t('alttracker.alt_add_banned', :email => @player.name)
          end
        end

        describe "unregister" do
          it "should unregister without unapproving" do
            expect(Registration.unregister(char(@teryth))[:message]).to eq t('alttracker.alt_unregistered', :name => @teryth.name)
            expect(char(@teryth).player).to be_nil
            expect(char(@teryth).is_approved?).to be true
            expect(Registration.unregister(char(@teryth))[:error]).to eq t('alttracker.not_registered', :name => @teryth.name)
          end
        end
      end

      describe "the commands" do
        it "should give the same messages as the shared logic" do
          client = RegistrationCaptureClient.new
          ChangeEmailCmd.new(client, Command.new("email #{@other_player.name}"), char(@teryth)).on_command
          expect(client.failures).to eq [ t('alttracker.email_taken', :email => @other_player.name) ]

          client.clear
          RegisterPlayerCmd.new(client, Command.new("register #{@corlana.name}=lanternfish"), char(@newbie)).on_command
          expect(client.successes).to eq [ t('alttracker.register_ok', :name => @newbie.name, :email => @player.name) ]
        end
      end

      describe "the Alt Registration tab" do
        it "should show the player their registration, with the code word" do
          view = handle(AltRegistrationRequestHandler, @corlana, 'id' => @teryth.id)
          expect(view[:can_view]).to be true
          expect(view[:email]).to eq @player.name
          expect(view[:codeword]).to eq "lanternfish"
          expect(view[:characters_text]).to eq [ @corlana.name, @teryth.name ].sort.to_sentence
          expect(view[:is_own]).to be true
          expect(view[:is_self]).to be false
          expect(view[:is_staff]).to be false
        end

        it "should tell anyone else only the character's name" do
          view = handle(AltRegistrationRequestHandler, @vael, 'id' => @teryth.id)
          expect(view).to eq({ name: @teryth.name, can_view: false })
        end

        it "should show staff who manage alts the registration and the staff tools" do
          view = handle(AltRegistrationRequestHandler, @admin, 'id' => @teryth.name)
          expect(view[:codeword]).to eq "lanternfish"
          expect(view[:is_staff]).to be true
          expect(view[:is_own]).to be false
        end

        it "should show an unregistered character to themself" do
          view = handle(AltRegistrationRequestHandler, @newbie, 'id' => @newbie.id)
          expect(view[:registered]).to be false
          expect(view[:is_self]).to be true
          expect(view[:email]).to be_nil
        end

        it "should write a list of names with links in the right places" do
          expect(Web.name_list([ "A", "B" ]).map { |n| n[:before] }).to eq [ "", " and " ]
          expect(Web.name_list([ "A", "B", "C" ]).map { |n| n[:before] }).to eq [ "", ", ", ", and " ]
        end

        it "should let only the character themself register" do
          answer = handle(AltRegisterRequestHandler, @corlana, 'id' => @newbie.id, 'target' => @player.name, 'codeword' => "lanternfish")
          expect(answer).to eq({ error: t('dispatcher.not_allowed') })

          answer = handle(AltRegisterRequestHandler, @newbie, 'id' => @newbie.id, 'target' => @player.name, 'codeword' => "lanternfish")
          expect(answer[:message]).to eq t('alttracker.register_ok', :name => @newbie.name, :email => @player.name)
          expect(answer[:registration][:registered]).to be true
          expect(answer[:registration][:characters].map { |c| c[:name] }).to include(@newbie.name)
        end

        it "should pass on a refusal" do
          answer = handle(AltRegisterRequestHandler, @newbie, 'id' => @newbie.id, 'target' => @player.name, 'codeword' => "wrong")
          expect(answer).to eq({ error: t('alttracker.email_already_registered', :email => @player.name) })
        end

        it "should let the player change the email and code word from any of their characters" do
          answer = handle(AltChangeEmailRequestHandler, @corlana, 'id' => @teryth.id, 'email' => "moved#{@tag}@example.com")
          expect(answer[:registration][:email]).to eq "moved#{@tag}@example.com"

          answer = handle(AltChangeCodewordRequestHandler, @corlana, 'id' => @teryth.id, 'codeword' => "newword")
          expect(answer[:message]).to eq t('alttracker.codeword_ok')
          expect(Player[@player.id].codeword).to eq "newword"
        end

        it "should refuse another player's changes" do
          expect(handle(AltChangeEmailRequestHandler, @vael, 'id' => @teryth.id, 'email' => "x#{@tag}@example.com")).to eq({ error: t('dispatcher.not_allowed') })
          expect(handle(AltChangeCodewordRequestHandler, @vael, 'id' => @teryth.id, 'codeword' => "x")).to eq({ error: t('dispatcher.not_allowed') })
          expect(Player[@player.id].codeword).to eq "lanternfish"
        end

        it "should let only staff who manage alts register as alt and unregister" do
          expect(handle(AltAddAltRequestHandler, @corlana, 'id' => @newbie.id, 'existing' => @corlana.name)).to eq({ error: t('dispatcher.not_allowed') })
          expect(handle(AltUnregisterRequestHandler, @corlana, 'id' => @teryth.id)).to eq({ error: t('dispatcher.not_allowed') })

          answer = handle(AltAddAltRequestHandler, @admin, 'id' => @newbie.id, 'existing' => @vael.name)
          expect(answer[:message]).to eq t('alttracker.alt_manual_add', :newname => @newbie.name, :alt => @vael.name)
          expect(char(@newbie).player).to eq @other_player

          answer = handle(AltUnregisterRequestHandler, @admin, 'id' => @teryth.id)
          expect(answer[:message]).to eq t('alttracker.alt_unregistered', :name => @teryth.name)
          expect(answer[:registration][:registered]).to be false
        end

        it "should answer a character that doesn't exist" do
          expect(handle(AltRegistrationRequestHandler, @corlana, 'id' => "Nobody#{@tag}")).to eq({ error: t('webportal.not_found') })
        end
      end

      describe "Alt Lookup" do
        it "should be only for staff who manage alts" do
          expect(handle(AltLookupRequestHandler, @corlana, 'target' => @player.name)).to eq({ error: t('dispatcher.not_allowed') })
        end

        it "should find a player by email or name" do
          answer = handle(AltLookupRequestHandler, @admin, 'target' => @teryth.name)
          expect(answer[:players].map { |p| p[:email] }).to eq [ @player.name ]
          expect(answer[:players].first[:banned]).to be false
          expect(answer[:can_unban]).to be true

          expect(handle(AltLookupRequestHandler, @admin, 'target' => "nobody#{@tag}@example.com")).to eq({ error: t('alttracker.no_player_found', :target => "nobody#{@tag}@example.com") })
        end

        it "should show a ban: who, when, why, the job, the characters then and now, and the hint" do
          Login.ban_player(@admin, char(@corlana), "Harassment")
          char(@teryth).delete

          player = handle(AltLookupRequestHandler, @admin, 'target' => @player.name)[:players].first
          expect(player[:banned]).to be true
          expect(player[:unrecorded_ban]).to be_nil
          ban = player[:bans].first
          expect(ban[:current]).to be true
          expect(ban[:by]).to eq @admin.name
          expect(ban[:reason]).to eq "Harassment."
          expect(ban[:job]).not_to be_nil
          expect(ban[:characters].map { |c| [ c[:name], c[:exists] ] }).to eq [ [ @corlana.name, true ], [ @teryth.name, false ] ]
          expect(ban[:hint]).to eq "#{t('alttracker.web_gone_one', :names => @teryth.name)} #{t('alttracker.web_still_approved_one', :names => @corlana.name)}"
          expect(player[:characters].map { |c| c[:name] }).to eq [ @corlana.name ]
        end

        it "should mark a ban from before the game kept a record" do
          @player.update(banned: "Ban evasion")
          player = handle(AltLookupRequestHandler, @admin, 'target' => @player.name)[:players].first
          expect(player[:unrecorded_ban]).to eq "Ban evasion."
          expect(player[:bans]).to eq []
        end

        it "should lift a ban for an admin only, and show it lifted" do
          Login.ban_player(@admin, char(@corlana), "Harassment")
          expect(handle(AltUnbanRequestHandler, @corlana, 'target' => @player.name)).to eq({ error: t('dispatcher.not_allowed') })

          answer = handle(AltUnbanRequestHandler, @admin, 'target' => @player.name)
          sites = [ char(@corlana).last_ip, char(@teryth).last_ip ]
          expect([ sites, sites.reverse ].map { |s| t('alttracker.unbanned', :email => @player.name, :sites => s.join(", ")) }).to include(answer[:message])
          expect(answer[:passwords]).to eq t('alttracker.web_unban_passwords')
          expect(answer[:player][:banned]).to be false
          ban = answer[:player][:bans].first
          expect(ban[:current]).to be false
          expect(ban[:lifted_by]).to eq @admin.name
          expect(Player[@player.id].banned).to be_nil
        end
      end

      describe "the Banned page's note" do
        it "should name the ban a removed site belonged to and the sites it still blocks" do
          Login.ban_player(@admin, char(@corlana), "Harassment")
          site = char(@corlana).last_ip
          Login.remove_site_ban(@admin, site)

          note = Web.site_removed_note(site, @admin)
          expect(note[:general]).to be false
          expect(note[:bans].first).to include(site: site, email: @player.name, by: @admin.name, other_sites: char(@teryth).last_ip)
        end

        it "should say 'stay blocked' for more than one remaining site, in the game and on the portal" do
          third = Character.create(:name => "Third#{@tag}", :player => @player, :last_ip => "10.6.#{@tag % 250}.3")
          Login.ban_player(@admin, char(@corlana), "Harassment")
          site = char(@corlana).last_ip
          Login.remove_site_ban(@admin, site)

          note = Web.site_removed_note(site, @admin)
          expect(note[:bans].first[:other_sites_many]).to be true
          others = note[:bans].first[:other_sites]
          expect(others).to include(char(@teryth).last_ip, third.last_ip)
          date = note[:bans].first[:date]
          expect(Bans.site_removed_note(site, @admin)).to eq t('alttracker.ban_remove_note_many', :site => site, :by => @admin.name,
            :email => @player.name, :date => date, :sites => others)
          third.delete
        end

        it "should give the general reminder for a site no recorded ban covered" do
          expect(Web.site_removed_note("192.0.2.#{@tag % 250}", @admin)).to eq({ general: true })
        end

        it "should come back from removing a site on the portal" do
          Login.ban_player(@admin, char(@corlana), "Harassment")
          site = char(@corlana).last_ip
          answer = Login::BanRemoveRequestHandler.new.handle(request(@admin, 'site' => site))
          expect(answer[:note][:bans].first[:email]).to eq @player.name
        end
      end
    end
  end
end
