module AresMUSH
  module AltTracker
    # The portal's requests for the Alt Registration tabs (profile and chargen), Alt Lookup, and Lift Ban. Each does
    # what its game command does, through AltTracker::Registration or AltTracker::Bans. A change answers with the
    # message the command gives and the registration as it now stands; a refusal answers { error: }.
    module WebRequests
      # The logged-in viewer and the character the request names, or an error to answer with.
      def self.load(request)
        error = Website.check_login(request)
        return [ nil, error ] if error

        id = request.args['id'].to_s
        char = id.blank? ? nil : (Character[id] || Character.find_one_by_name(id))
        return [ nil, { error: t('webportal.not_found') } ] if !char
        [ char, nil ]
      end

      def self.answer(result, char, viewer)
        return { error: result[:error] } if result[:error]
        { message: result[:message], registration: Web.registration_view(Character[char.id], viewer) }
      end

      def self.not_allowed
        { error: t('dispatcher.not_allowed') }
      end
    end

    class AltRegistrationRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        # Someone who can't see the registration (an approver looking at a chargen page) learns only that.
        return { name: char.name, can_view: false } if !Web.can_view?(request.enactor, char)

        Web.registration_view(char, request.enactor)
      end
    end

    # register: a character registers only themself, as in the game.
    class AltRegisterRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        return WebRequests.not_allowed if request.enactor != char

        result = Registration.register(char, request.args['target'], request.args['codeword'])
        WebRequests.answer(result, char, request.enactor)
      end
    end

    # email: from any of the player's registered characters, as in the game.
    class AltChangeEmailRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        return WebRequests.not_allowed if !Registration.same_player?(request.enactor, char)

        result = Registration.change_email(char, request.args['email'])
        WebRequests.answer(result, char, request.enactor)
      end
    end

    class AltChangeCodewordRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        return WebRequests.not_allowed if !Registration.same_player?(request.enactor, char)

        result = Registration.change_codeword(char, request.args['codeword'])
        WebRequests.answer(result, char, request.enactor)
      end
    end

    # alt/add
    class AltAddAltRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        return WebRequests.not_allowed if !Registration.can_manage?(request.enactor)

        result = Registration.add_alt(char.name, request.args['existing'])
        WebRequests.answer(result, char, request.enactor)
      end
    end

    # alt/unregister
    class AltUnregisterRequestHandler
      def handle(request)
        char, error = WebRequests.load(request)
        return error if error
        return WebRequests.not_allowed if !Registration.can_manage?(request.enactor)

        result = Registration.unregister(char)
        WebRequests.answer(result, char, request.enactor)
      end
    end

    # alts <name or email>
    class AltLookupRequestHandler
      def handle(request)
        error = Website.check_login(request)
        return error if error
        enactor = request.enactor
        return WebRequests.not_allowed if !Registration.can_manage?(enactor)

        target = request.args['target'].to_s.strip
        return { error: t('alttracker.missing_target') } if target.blank?

        players = AltTracker.lookup_players(target, enactor)
        return { error: t('alttracker.no_player_found', :target => target) } if players.empty?

        { players: players.map { |p| Web.lookup_view(p, enactor) }, can_unban: enactor.is_admin? }
      end
    end

    # alt/unban: Admin only, as `ban` is. The portal sends the player's email.
    class AltUnbanRequestHandler
      def handle(request)
        error = Website.check_login(request)
        return error if error
        enactor = request.enactor
        return WebRequests.not_allowed if !enactor.is_admin?

        target = request.args['target'].to_s.strip
        return { error: t('alttracker.missing_target') } if target.blank?

        result = Bans.unban(enactor, target)
        return { error: result[:error] } if result[:error]

        {
          message: result[:message],
          passwords: t('alttracker.web_unban_passwords'),
          player: Web.lookup_view(Player[result[:player].id], enactor)
        }
      end
    end
  end
end
