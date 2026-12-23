module AresMUSH
  module Pf2e

    # The portal's Level Advancement tab. Only the character sees it: staff have no view of someone else's
    # level-up, here or in the game.
    module AdvanceWeb

      WORDS = %w(pf2e.advance_web_out_of_date pf2e.advance_web_not_advancing pf2e.advance_web_already_started
                 pf2e.advance_web_undo_stale pf2e.advance_web_unfinished pf2e.advance_web_int_bonus pf2e.advance_web_staff_adds
                 pf2e.advance_web_was_reset pf2e.advance_web_was_finished pf2e.advance_web_request_familiar
                 pf2e.advance_web_request_patron pf2e.advance_web_request_companion pf2e.cg_web_step_done).freeze

      # Refusals the tab words for itself, by the key the game answers: each names a command the tab has a control
      # for. The reasons a level can't start are AdvanceView's. Any other refusal is given in the game's words.
      REFUSALS = {
        'pf2e.not_advancing' => 'pf2e.advance_web_not_advancing',
        'pf2e.draft_closed' => 'pf2e.advance_web_not_advancing',
        'pf2e.already_advancing' => 'pf2e.advance_web_already_started',
        'pf2e.draft_changed_elsewhere' => 'pf2e.advance_web_undo_stale'
      }.freeze

      # Why `viewer` may not see `char`'s level-up, or nil when they may.
      def self.refusal(char, viewer)
        return Err.new(:not_found, 'pf2e.profile_sheet_not_found') unless char
        return Err.new(:admin, 'pf2e.admin_no_sheet') if char.is_admin?
        return Err.new(:not_approved, 'pf2e.profile_sheet_none', 'name' => char.name) unless char.is_approved?
        return Err.new(:not_allowed, 'dispatcher.not_allowed') unless viewer == char

        nil
      end

      # One pick from the tab, through the same runner the commands use. Only the picks in
      # `ChargenStep::ADVANCE_WEB`. Answers the new view, with `notices` when the pick went through or `refused`
      # saying why it didn't.
      def self.act(char, action, args, stamp)
        name = action.to_s
        return ProfileSheet.error(Err.new(:unknown_action, 'pf2e.unknown_action', 'action' => name)) unless ChargenStep::ADVANCE_WEB.include?(name)

        from_current_page(char, stamp) do
          # Every pick but the start is the level's, and the familiar's and companion's picks would otherwise go to
          # staff at once.
          next [ Err.new(:not_advancing, 'pf2e.not_advancing'), [] ] unless name == 'start_advancement' || char.advancing

          args = ChargenWeb.clean(args)
          outcome = ChargenStep.run(char, name, args).outcome

          [ outcome, outcome.ok? ? notices(name, args, outcome) : [] ]
        end
      end

      # Undo or Redo from the tab, through the journal `advance/undo` and `advance/redo` use.
      def self.move(char, direction, stamp)
        from_current_page(char, stamp) do
          outcome = DraftJournal.move(char, direction)

          [ outcome, outcome.ok? ? [ render(outcome.messages.first) ] : [] ]
        end
      end

      def self.options(char, args)
        found = AdvanceOptions.of(char, args)

        found.is_a?(Err) ? ProfileSheet.error(found) : found
      end

      # Runs the block only for a page that shows the level as it stands. A player can make picks in the game while
      # the tab is open, and some picks replace an earlier one, so a page that loaded before the level changed
      # changes nothing. The block answers [ outcome, notices ].
      def self.from_current_page(char, stamp)
        return AdvanceView.of(char).merge(refused: t('pf2e.advance_web_out_of_date')) unless stamp.to_s == stamp_of(char)

        outcome, said = yield
        char = Character[char.id]
        view = AdvanceView.of(char)

        outcome.err? ? view.merge(refused: refused(outcome, view[:level], view[:xp])) : view.merge(notices: said)
      end

      # A digest of the level's draft, which every view carries and every change must send back.
      def self.stamp_of(char)
        DraftSnapshot.digest([ char.pf2_level, char.advancing ? true : false, char.pf2_to_assign || {}, char.pf2_advancement || {} ])
      end

      def self.refused(err, level, xp = 0)
        return t('pf2e.advance_web_unfinished', :level => level) if err.code == :outstanding
        return t(REFUSALS[err.key]) if REFUSALS.key?(err.key)

        AdvanceView.reason(err, :level => level, :xp => xp)
      end

      # ------------------------------------------------------------------------------
      # What a pick says
      # ------------------------------------------------------------------------------

      # What a pick tells the tab: starting a level nothing, since the page itself changes; a reset or a finish
      # what became of the level; and any other pick its undo step's words ("You selected Toughness as your
      # general feat."), with what the player must do next about it.
      def self.notices(name, args, outcome)
        case name
        when 'start_advancement' then []
        when 'reset_advancement' then [ t('pf2e.advance_web_was_reset', :level => outcome.state['level'].to_i + 1) ]
        when 'finish_advancement' then finished(outcome)
        else
          [ t('pf2e.cg_web_step_done', :step => ChargenStep.label(name, args, outcome)), intelligence(outcome), staff_adds(outcome.state),
            outcome.state['switch'] ].compact
        end
      end

      def self.intelligence(outcome)
        outcome.messages.any? { |message| message['key'] == 'pf2e.adv_int_mod_bonus' } ? t('pf2e.advance_web_int_bonus') : nil
      end

      # What to send staff about a feat they add to the sheet by hand: the one selected, the one a retrain takes,
      # or the one a choice gives.
      def self.staff_adds(state)
        name = state['feat'] || state['new'] || state['value']
        details = name.is_a?(String) ? Global.read_config('pf2e_feats', name) : nil
        asked = details.is_a?(Hash) ? details['staff_request'] : nil

        asked.present? ? t('pf2e.advance_web_staff_adds', :feat => name, :details => asked) : nil
      end

      # A finished level: anything that couldn't be applied, then the companion, its gear, and the requests the
      # level opened.
      def self.finished(outcome)
        state = outcome.state

        said = [ t('pf2e.advance_web_was_finished', :level => state['level']) ]
        said.concat(outcome.messages.select { |message| message['type'] == 'failure' }.map { |message| render(message) })
        said << ChargenView.plain(state['companion']) if state['companion']
        Array(state['gear']).each { |one| said << ChargenView.plain(t('pf2e.companion_gear_came_off', :name => one['name'], :item => one['item'])) }

        said + [ familiar_request(state), companion_request(state) ].compact
      end

      def self.familiar_request(state)
        number = state['familiar_request']
        return nil unless number

        state['patron'] ? t('pf2e.advance_web_request_patron', :number => number, :url => state['patron']) : t('pf2e.advance_web_request_familiar', :number => number)
      end

      def self.companion_request(state)
        number = state['companion_request']
        return nil unless number

        ChargenView.plain(t(state['companion_named'] ? 'pf2e.companion_request_opened' : 'pf2e.advance_web_request_companion', :number => number))
      end

      def self.render(message)
        ChargenView.plain(t(message['key'], **CharState.symbolize(message['args'])))
      end

      # What a Level Advancement request answers: the block's view of the character, or why it may not be
      # seen. Every request, whether it reads or writes, is for the logged-in character alone. The view is built
      # with the character's rows read once (`SheetReads.holding`).
      def self.answer(request)
        login = Website.check_login(request)
        return login if login

        char = Character[request.args['id']]

        refused = refusal(char, request.enactor)
        return ProfileSheet.error(refused) if refused

        SheetReads.holding(char) { yield(char) }
      end
    end
  end
end
