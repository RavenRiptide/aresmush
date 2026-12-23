module AresMUSH
  module Pf2e

    # The picks for a familiar (or pet) and an animal companion: a familiar's name, species, and form, a
    # specific familiar, a pet's two abilities, a choice a specific familiar asks for, and the companion's name.
    # `ChargenStep` runs each after its checks. In chargen and during a level each is one journal step; otherwise
    # it isn't, and the change goes to staff in a request.
    #
    # Each checks its value before it saves anything, and answers an Ok whose state names what was set (for the
    # journal's words) and whose messages are what the commands print, or the Err saying why not.
    module ChargenCreaturePicks

      # `{ 'field' => 'name', 'value' => 'Smudge' }`, for a name, species, or form.
      def self.set_familiar_detail(char, args)
        field = args['field'].to_s.downcase
        value = args['value'].to_s

        checked = case field
                  when 'name' then Familiar::Details.name(value).and_then { |name| Companion::Names.not_companion(char, name) }
                  when 'species' then Familiar::Details.species(value)
                  else Familiar::Details.form(value).and_then { |form| Familiar::Choices.form_allowed(char, form) }
                  end
        return checked if checked.err?

        request = Familiar.set!(char, field, checked.state)
        label = t("pf2e.familiar_field_#{field}")
        done = Ok.new(:state => { 'creature' => creature(char), 'field' => label, 'value' => checked.state })

        return done.with_message('pf2e.familiar_detail_set', 'field' => label, 'value' => checked.state) unless request

        done.with_message('pf2e.familiar_detail_set_request', 'field' => label, 'value' => checked.state, 'number' => request.id)
      end

      # `{ 'name' => 'Pipefox' }`, or `none` for an ordinary familiar. Another specific familiar asks other
      # things, so its choices start again.
      #
      # On an approved familiar, only a switch from the approved specific familiar goes to staff (`Familiar.switch?`).
      # Making an ordinary familiar a specific one is approved as it's made, or when the level that made it is finished.
      def self.choose_specific_familiar(char, args)
        checked = Familiar::Choices.specific(char, args['name'])
        return checked if checked.err?

        name = checked.state
        message = name ? t('pf2e.familiar_specific_set', :name => name) : t('pf2e.familiar_specific_cleared')
        comment = name ? t('pf2e.familiar_specific_comment', :name => name) : t('pf2e.familiar_specific_cleared_comment')
        state = Ok.new(:state => { 'specific' => name, 'cleared' => name.nil? })
        approved = Familiar.approved_record(char)

        done = if approved && Familiar.switch?(char, name)
                 switch_to(char, name, state)
               elsif approved
                 without_staff(char, comment, state, message) { |details| Familiar.give_specific(details, name, approved) }
               else
                 request = Familiar.change!(char, comment) { |pending| Familiar.give_specific(pending, name, nil) }
                 saved(char, state, message, request)
               end
        open = Familiar::Choices.open_choices(Character[char.id]).keys

        open.empty? ? done : done.with_ooc('pf2e.familiar_choices_open', 'words' => open.join(', '), 'word' => open.first)
      end

      # `{ 'abilities' => 'Fast Movement (land), Tough' }`: a plain pet's two abilities.
      def self.choose_pet_abilities(char, args)
        checked = Familiar::Choices.pet_abilities(char, args['abilities'])
        return checked if checked.err?

        abilities = Familiar.abilities_text(checked.state)
        request = Familiar.change!(char, t('pf2e.familiar_pet_comment', :abilities => abilities)) do |pending|
          pending['pet_abilities'] = checked.state
        end

        saved(char, Ok.new(:state => { 'abilities' => abilities }), t('pf2e.familiar_pet_set', :abilities => abilities), request)
      end

      # `{ 'choice' => 'skill', 'answer' => 'Arcana' }`: a choice a specific familiar or Leshy Familiar asks for.
      def self.make_familiar_choice(char, args)
        checked = Familiar::Choices.choose(char, args['choice'], args['answer'])
        return checked if checked.err?

        word, answer = checked.state
        label = t(Familiar::Choices.open_choices(char)[word]['label'])

        comment = t('pf2e.familiar_choice_comment', :label => label, :answer => answer)
        state = Ok.new(:state => { 'answer' => answer, 'label' => label })
        message = t('pf2e.familiar_choice_set', :label => label, :answer => answer)
        choose = lambda { |details| details['choices'] = (details['choices'] || {}).merge(word => answer) }

        # An approved familiar's choices need no staff, unless they're for a specific familiar a switch waits on.
        if Familiar.approved?(char) && !Familiar.switch_waiting?(char)
          return without_staff(char, comment, state, message, &choose)
        end

        saved(char, state, message, Familiar.change!(char, comment, &choose))
      end

      # A change to an approved familiar that needs no staff: made now, or during a level, made when it's finished.
      def self.without_staff(char, comment, state, message, &change)
        if char.advancing
          Familiar.change!(char, comment, staff: false, &change)
        else
          Familiar.apply!(char, comment, &change)
        end

        state.with_message('pf2e.cg_step_text', 'text' => message)
      end

      # A switch from the approved specific familiar to `name`: a request flagged as a switch, opened now, or once
      # the level is finished.
      def self.switch_to(char, name, state)
        old = Familiar.approved_record(char)['specific']
        words = { :old => old, :new => Familiar.specific_words(name) }
        request = Familiar.change!(char, Familiar.switch_comment(char, name)) { |pending| Familiar.give_specific(pending, name, nil) }

        text = if request
                 t('pf2e.familiar_specific_switch_request', **words, :number => request.id)
               else
                 t('pf2e.familiar_specific_switch_level', **words)
               end
        # The state carries the words too, for the Level Advancement tab, whose notice is otherwise the step's.
        Ok.new(:state => state.state.merge('switch' => text)).with_message('pf2e.cg_step_text', 'text' => text)
      end

      # `{ 'name' => 'Ash' }`: the animal companion's name, for staff to approve.
      def self.name_companion(char, args)
        checked = Companion::Names.name(args['name'], char)
        return checked if checked.err?

        name = checked.state
        replacing = Companion.replacement(char)
        request = Companion.set_name!(char, name)
        done = Ok.new(:state => { 'name' => name })

        return done.with_message('pf2e.companion_name_set_replacement', 'name' => name) if replacing
        return done.with_message('pf2e.companion_name_set_request', 'name' => name, 'number' => request.id) if request
        return done.with_message('pf2e.companion_name_set_level', 'name' => name) if char.advancing

        done.with_message('pf2e.companion_name_set', 'name' => name)
      end

      # What the player calls the creature: a pet from the Pet feat alone, a familiar otherwise.
      def self.creature(char)
        Familiar::Choices.plain_pet?(char) ? 'pet' : 'familiar'
      end

      # The change was saved: what it is, then where it waits for staff. A change with no request after
      # approval is one made during a level.
      def self.saved(char, outcome, message, request)
        waits = if request
                  t('pf2e.familiar_waits_request', :number => request.id)
                else
                  t(char.advancing ? 'pf2e.familiar_waits_level' : 'pf2e.familiar_waits_app')
                end

        outcome.with_message('pf2e.cg_step_text', 'text' => "#{message} #{waits}")
      end
    end
  end
end
