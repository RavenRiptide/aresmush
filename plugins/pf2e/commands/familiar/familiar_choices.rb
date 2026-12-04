module AresMUSH
  module Pf2e

    # What a refused detail or pick says, rendered for the player. Here rather than in familiar_set.rb
    # because this file loads first (a plugin's files load in sorted order) and every familiar command uses it.
    module FamiliarOutcome
      def rendered(failure)
        t(failure.key, **failure.args.transform_keys(&:to_sym))
      end
    end

    # What the familiar commands that set a detail or make a pick share: `ChargenStep` checks the answer and
    # saves it, as it does for the portal.
    module FamiliarPickCommand
      def pick(action, args)
        ChargenStep.emit!(client, ChargenStep.run(enactor, action, args))
      end
    end

    # familiar/specific <specific familiar>, or familiar/specific none: makes their familiar a specific
    # familiar (Player Core 2), whose choices are then made with familiar/choose.
    class PF2FamiliarSpecificCmd
      include CommandHandler
      include FamiliarPickCommand

      attr_accessor :value

      def parse_args
        self.value = cmd.args.to_s
      end

      def required_args
        [ self.value.strip.empty? ? nil : self.value ]
      end

      def handle
        pick('choose_specific_familiar', 'name' => self.value)
      end
    end

    # familiar/pet <ability>, <ability>: a plain pet's two abilities, fixed when it is gained.
    class PF2FamiliarPetCmd
      include CommandHandler
      include FamiliarPickCommand

      attr_accessor :value

      def parse_args
        self.value = cmd.args.to_s
      end

      def required_args
        [ self.value.strip.empty? ? nil : self.value ]
      end

      def handle
        pick('choose_pet_abilities', 'abilities' => self.value)
      end
    end

    # familiar/choose <choice>=<answer>: a choice their specific familiar or Leshy Familiar asks for.
    class PF2FamiliarChooseCmd
      include CommandHandler
      include FamiliarPickCommand

      attr_accessor :word, :answer

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        self.word = trim_arg(args.arg1)
        self.answer = trim_arg(args.arg2)
      end

      def required_args
        [ self.word, self.answer ]
      end

      def handle
        pick('make_familiar_choice', 'choice' => self.word, 'answer' => self.answer)
      end
    end
  end
end
