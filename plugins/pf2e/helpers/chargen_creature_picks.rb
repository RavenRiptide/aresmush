module AresMUSH
  module Pf2e

    # The picks for a familiar (or pet) and an animal companion: a familiar's name, species, and form, a
    # specific familiar, a pet's two abilities, a choice a specific familiar asks for, and the companion's name.
    # `ChargenStep` runs each after its checks. In chargen each is one journal step; after approval it isn't,
    # and the change goes to staff in a request.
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
      def self.choose_specific_familiar(char, args)
        checked = Familiar::Choices.specific(char, args['name'])
        return checked if checked.err?

        name = checked.state
        message = name ? t('pf2e.familiar_specific_set', :name => name) : t('pf2e.familiar_specific_cleared')
        comment = name ? t('pf2e.familiar_specific_comment', :name => name) : t('pf2e.familiar_specific_cleared_comment')

        request = Familiar.change!(char, comment) do |pending|
          pending.delete('choices') unless pending['specific'] == name
          pending['specific'] = name
        end

        done = saved(Ok.new(:state => { 'specific' => name, 'cleared' => name.nil? }), message, request)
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

        saved(Ok.new(:state => { 'abilities' => abilities }), t('pf2e.familiar_pet_set', :abilities => abilities), request)
      end

      # `{ 'choice' => 'skill', 'answer' => 'Arcana' }`: a choice a specific familiar or Leshy Familiar asks for.
      def self.make_familiar_choice(char, args)
        checked = Familiar::Choices.choose(char, args['choice'], args['answer'])
        return checked if checked.err?

        word, answer = checked.state
        label = t(Familiar::Choices.open_choices(char)[word]['label'])

        request = Familiar.change!(char, t('pf2e.familiar_choice_comment', :label => label, :answer => answer)) do |pending|
          pending['choices'] = (pending['choices'] || {}).merge(word => answer)
        end

        saved(Ok.new(:state => { 'answer' => answer, 'label' => label }),
              t('pf2e.familiar_choice_set', :label => label, :answer => answer), request)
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

        done.with_message('pf2e.companion_name_set', 'name' => name)
      end

      # What the player calls the creature: a pet from the Pet feat alone, a familiar otherwise.
      def self.creature(char)
        Familiar::Choices.plain_pet?(char) ? 'pet' : 'familiar'
      end

      # The change was saved: what it is, then where it waits for staff.
      def self.saved(outcome, message, request)
        waits = request ? t('pf2e.familiar_waits_request', :number => request.id) : t('pf2e.familiar_waits_app')

        outcome.with_message('pf2e.cg_step_text', 'text' => "#{message} #{waits}")
      end
    end
  end
end
