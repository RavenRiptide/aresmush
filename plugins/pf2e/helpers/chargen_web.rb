module AresMUSH
  module Pf2e

    # The Pathfinder 2e tab of the portal's chargen page. A character in chargen sees their own sheet as it
    # stands, and staff who approve applications see it too, read-only. Approved characters and admins have
    # no chargen sheet to show.
    module ChargenWeb

      # Why `viewer` may not see `char`'s chargen sheet, or nil when they may. With `write:`, why they may not
      # change it: only the player makes their own choices, and not while their application is submitted.
      def self.refusal(char, viewer, write: false)
        return Err.new(:not_found, 'pf2e.profile_sheet_not_found') unless char
        return Err.new(:admin, 'pf2e.admin_no_sheet') if char.is_admin?
        return Err.new(:approved, 'pf2e.cg_web_approved', 'name' => char.name) if char.is_approved?
        return Err.new(:not_allowed, 'dispatcher.not_allowed') unless viewer == char || AresMUSH::Chargen.can_approve?(viewer)
        return nil unless write
        return Err.new(:not_allowed, 'dispatcher.not_allowed') unless viewer == char
        return Err.new(:submitted, 'chargen.app_in_progress') if AresMUSH::Chargen.check_chargen_locked(char)

        nil
      end

      # Whether the tab offers `viewer` its controls: the same question as `refusal` with `write:`.
      def self.editable?(char, viewer)
        refusal(char, viewer, write: true).nil?
      end

      # Whether `viewer` sees the sheet as staff rather than as its owner.
      def self.staff?(char, viewer)
        viewer != char
      end

      # The words the tab shows once a stage is locked in, and the feat choices locking it opened.
      LOCKED = { 'info' => 'pf2e.cg_web_locked_info', 'abilities' => 'pf2e.cg_web_locked_attributes',
                 'skills' => 'pf2e.cg_web_locked_skills', 'featskills' => 'pf2e.cg_web_locked_featskills' }.freeze

      # One pick from the tab, through the same runner the commands use. Only the picks in `ChargenStep::WEB`.
      # Answers the new view, with `notices` when the pick went through or `refused` saying why it didn't.
      def self.act(char, viewer, action, args)
        name = action.to_s
        return ProfileSheet.error(Err.new(:unknown_action, 'pf2e.unknown_action', 'action' => name)) unless ChargenStep::WEB.include?(name)

        args = clean(args)
        result = ChargenStep.run(char, name, args)

        respond(char, viewer, result.outcome, result.outcome.ok? ? notices(name, args, result.notices, result.outcome.state) : [])
      end

      # One page of a step 4 list (`ChargenOptions`): `element`, `filter`, `page`, `all` to show what can't be
      # selected yet as well, and `replace` for the spell a spell pick would take the place of.
      def self.options(char, args)
        found = ChargenOptions.of(char, args['element'], args['filter'].to_s, args['page'].to_i, args['all'].to_s == 'true',
                                  args['replace'].to_s.strip)

        found.is_a?(Err) ? ProfileSheet.error(found) : found
      end

      # Undo or Redo from the tab, through the journal `cg/undo` and `cg/redo` use.
      def self.move(char, viewer, direction)
        outcome = DraftJournal.move(char, direction)
        said = outcome.ok? ? [ ChargenView.plain(t(outcome.messages.first['key'], **CharState.symbolize(outcome.messages.first['args']))) ] : []

        respond(char, viewer, outcome, said)
      end

      def self.respond(char, viewer, outcome, notices)
        view = ChargenView.of(Character[char.id], viewer)

        return view.merge(refused: ChargenView.plain(t(outcome.key, **CharState.symbolize(outcome.args)))) if outcome.err?

        view.merge(notices: notices)
      end

      # The step 4 picks that tell the tab what they did in the words of their undo step: "You named your animal
      # companion Ash."
      STEP_DONE = %w(learn_spell learn_innate_spell choose_makeshift_spell choose_divine_font set_familiar_detail
                     choose_specific_familiar choose_pet_abilities make_familiar_choice name_companion).freeze

      # What a pick tells the tab: the feat selected, the option chosen, what a spell, font, familiar, or companion
      # pick did, or, for a commit, that the stage is locked in and any feat choices it opened for step 4.
      def self.notices(name, args, entries, state = nil)
        return [ t('pf2e.cg_web_took_feat', :feat => state['feat']) ] if name == 'select_feat'
        return [ t('pf2e.cg_web_chose_option', :value => state['value'], :choice => state['choice']) ] if name == 'choose_option'
        return [ t('pf2e.cg_web_step_done', :step => ChargenStep.label(name, args, Ok.new(:state => state))) ] if STEP_DONE.include?(name)
        return [] unless name == 'commit_stage'

        locked = LOCKED[Chargen::Lifecycle.stage_for(args['stage'])]
        choices = entries.select { |entry| entry['kind'] == 'choices' }.flat_map { |entry| entry['options'] }

        said = locked ? [ t(locked) ] : []
        said << t('pf2e.cg_web_notice_choices', :options => choices.to_sentence) unless choices.empty?
        said
      end

      # The tab's arguments as the commands would give them: text only, keyed by name.
      def self.clean(args)
        return {} unless args.is_a?(Hash)

        args.each_with_object({}) { |(key, value), found| found[key.to_s] = value.to_s.strip unless value.is_a?(Hash) || value.is_a?(Array) }
      end

      # What a chargen request answers: the block's view of the character, or why it may not be seen. Every
      # request needs a logged-in viewer. The view is built with the character's rows read once
      # (`SheetReads.holding`).
      def self.answer(request, write: false)
        login = Website.check_login(request)
        return login if login

        char = Character[request.args['id']]
        viewer = request.enactor

        refused = refusal(char, viewer, write: write)
        return ProfileSheet.error(refused) if refused

        SheetReads.holding(char) { yield(char, viewer) }
      end
    end
  end
end
