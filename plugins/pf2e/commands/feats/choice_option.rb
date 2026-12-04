module AresMUSH
  module Pf2e

    # Resolves a choice a feat or a class feature carries.
    #
    # `cg/option` and `advance/option` are this one command. They differ in one thing: a choice made
    # during a level-up is staged for `advance/done`, and one made during chargen applies straight
    # away, because chargen's boundary is approval and there is nothing later to stage it for.
    #
    # Both accept `<choice>=<value>`, or `feat/<choice>` and `charclass/<feature>` where a name is
    # ambiguous. Without a value, they describe what may be picked. A pick goes through `ChargenStep`:
    # `choose_option` for a feat's choice, which the portal uses too, and `advance_option` for a class
    # feature's option during a level-up.
    class PF2ChoiceOptionCmd
      include CommandHandler

      TYPES = [ 'feat', 'charclass' ].freeze

      attr_accessor :type, :option, :value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        left = trim_arg(args.arg1)
        self.value = trim_arg(args.arg2)

        if left && left.include?("/")
          parts = left.split("/", 2)
          self.type = downcase_arg(parts[0])
          self.option = trim_arg(parts[1])
        else
          self.type = nil
          self.option = left
        end
      end

      def required_args
        [ self.option ]
      end

      # Asked again by the runner; asked here too so it still comes before the other checks, as it always has,
      # and before describing a choice's options.
      def check_drafting
        refused = Pf2e::ChargenStep::CHECKS['drafting'].call(enactor, {})

        refused ? t(refused.key, **Pf2e::CharState.symbolize(refused.args)) : nil
      end

      def check_known_type
        return nil if self.type.nil? || TYPES.include?(self.type)

        t('pf2e.bad_element', :invalid => self.type, :options => TYPES.join(', '))
      end

      def handle
        # A class feature option is only ever reachable bare or under charclass/.
        return handle_class_option if self.type != 'feat' && class_option_feature

        return describe_feat_choice if self.value.blank?

        result = Pf2e::ChargenStep.run(enactor, 'choose_option', 'option' => self.option, 'value' => self.value, 'source' => self.type)

        Pf2e::ChargenStep.emit!(client, result)
      end

      private

      def describe_feat_choice
        found = Pf2e.validate_feat_choice(enactor, self.option, self.type)

        return client.emit_failure(found) unless found.is_a?(Array)

        client.emit Pf2e.describe_choice_options(enactor, found[0], found[1])
      end

      # The pending class feature matching self.option, or nil.
      def class_option_feature
        return @class_option_feature if defined?(@class_option_feature)

        @class_option_feature = pending_features.keys.find { |f| f.to_s.casecmp?(self.option.to_s) }
      end

      # The feature list a level left open, wherever it was put.
      def pending_features
        to_assign = enactor.pf2_to_assign || {}
        slot = Pf2e::Advancement::Options::SLOTS.find { |key| to_assign[key].is_a?(Hash) }

        slot ? to_assign[slot] : {}
      end

      def handle_class_option
        feature = class_option_feature

        if self.value.blank?
          options = Pf2e::Advancement::Options.option_list(pending_features[feature])

          client.emit t('pf2e.choice_options', :choice => feature, :options => options.sort.join(", "))
          return
        end

        result = Pf2e::ChargenStep.run(enactor, 'advance_option', 'feature' => feature, 'value' => self.value)

        Pf2e::ChargenStep.emit!(client, result)
      end
    end
  end
end
