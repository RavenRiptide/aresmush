module AresMUSH
  module AltTracker
    # What `register`, `email`, `codeword`, `alt/add`, and `alt/unregister` do, shared by the commands and the
    # portal's requests so the two can't drift apart. Each returns { error: message } or { message: message }.
    module Registration

      # Registers char by email or by another character's name. An email nobody has registered yet starts a new
      # registration with this code word; anything else joins an existing registration and needs its code word.
      def self.register(char, target, codeword)
        target = target.to_s.strip
        codeword = codeword.to_s.strip
        return { error: t('alttracker.missing_target') } if target.blank?
        return { error: t('alttracker.missing_codeword') } if codeword.blank?

        is_email = AltTracker.is_email?(target)
        player = is_email ? AltTracker.find_player_by_email(target, char) : Character.find_one_by_name(target)&.player

        if !player
          return { error: t('alttracker.must_use_email') } if !is_email
          player = Player.create(name: target, codeword: codeword)
          char.update(player: player)
          return { message: t('alttracker.register_ok', :name => char.name, :email => player.name) }
        end

        return { error: t('alttracker.player_banned') } if player.banned

        if codeword != player.codeword
          # A player registering for the first time can pick an email that is already on file; say so, or a bare
          # "code word doesn't match" reads as a broken command.
          return { error: t(is_email ? 'alttracker.email_already_registered' : 'alttracker.invalid_codeword', :email => target) }
        end

        char.update(player: player)
        { message: t('alttracker.register_ok', :name => char.name, :email => player.name) }
      end

      # Changes the email of char's registration. One player per email: an address another player has is refused,
      # whatever its letter case.
      def self.change_email(char, email)
        email = email.to_s.strip
        return { error: t('alttracker.invalid_email') } if !AltTracker.is_email?(email)

        player = char.player
        return { error: t('alttracker.not_registered', :name => char.name) } if !player

        other = AltTracker.find_player_by_email(email, char)
        return { error: t('alttracker.email_taken', :email => email) } if other && other != player

        player.update(name: email)
        { message: t('alttracker.email_ok', :email => email) }
      end

      def self.change_codeword(char, codeword)
        codeword = codeword.to_s.strip
        return { error: t('alttracker.missing_codeword') } if codeword.blank?

        player = char.player
        return { error: t('alttracker.not_registered', :name => char.name) } if !player

        player.update(codeword: codeword)
        { message: t('alttracker.codeword_ok') }
      end

      # Staff: registers the character named new_name to the registration of existing_name, without a code word.
      def self.add_alt(new_name, existing_name)
        return { error: t('alttracker.missing_existing') } if existing_name.to_s.strip.blank?

        new_char = Character.find_one_by_name(new_name)
        existing = Character.find_one_by_name(existing_name)
        if !(new_char && existing)
          return { error: t('alttracker.one_does_not_exist', :new => new_name, :existing => existing_name) }
        end

        player = existing.player
        return { error: t('alttracker.not_registered', :name => existing.name) } if !player
        return { error: t('alttracker.alt_add_banned', :email => player.name) } if player.banned

        new_char.update(player: player)
        { message: t('alttracker.alt_manual_add', :newname => new_char.name, :alt => existing.name) }
      end

      # Staff: takes char off its registration. Approval isn't touched.
      def self.unregister(char)
        return { error: t('alttracker.not_registered', :name => char.name) } if !char.player

        char.update(player: nil)
        { message: t('alttracker.alt_unregistered', :name => char.name) }
      end

      def self.can_manage?(char)
        !!char&.has_permission?("manage_alts")
      end

      # The character's own player, on any of their registered characters.
      def self.same_player?(viewer, char)
        return false if !viewer || !char
        viewer == char || (!!viewer.player && viewer.player == char.player)
      end
    end
  end
end
