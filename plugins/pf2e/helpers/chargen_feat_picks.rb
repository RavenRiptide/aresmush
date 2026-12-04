module AresMUSH
  module Pf2e

    # The two chargen picks that need the live sheet as well as the draft: spending a feat slot, and resolving a
    # choice a feat or class feature carries. `ChargenStep` runs both, after its checks and inside one journal
    # step, so `cg/feat`, `cg/option`, `advance/option` and the portal share them.
    #
    # Each answers an Ok whose state names what was picked (for the journal's words) and whose messages are
    # what the commands print: the headline first, then each thing the pick gave as an aside. A message the
    # helpers already rendered travels as `pf2e.cg_step_text`. A refusal is an Err the same way.
    module ChargenFeatPicks

      # Spends one of the feat slots chargen handed out: `{ 'type' => 'ancestry', 'feat' => 'Khazadi Lore' }`.
      #
      # The same three pieces as `advance/feat`: Advancement::Feats for whether the feat may go in the slot,
      # Advancement::FeatGain for everything gaining it implies, and the questions that need the live sheet
      # (the repeat limit, the prerequisites). The two differ in which level a prerequisite is measured
      # against, and in nothing else.
      def self.select_feat(char, args)
        type = args['type'].to_s.downcase
        found = Pf2e.get_feat_details(args['feat'].to_s)

        return said_err(:no_feat, Pf2e.feat_lookup_failure(args['feat'].to_s, found)) if found.is_a?(String)

        fname, fdetails = found
        state = CharState.of(char)

        failure = Advancement::Feats.check_slot(state, type, args['feat'].to_s, fdetails)
        return failure if failure

        repeat = Pf2e.feat_repeat_block(char, fname, fdetails)
        return said_err(:repeat, repeat) if repeat

        unless Pf2e.can_take_feat?(char, fname)
          return said_err(:does_not_qualify, Pf2e.explain_feat_block(char, fdetails, fname) || t('pf2e.does_not_qualify'))
        end

        outcome = Advancement::Feats.spend_slot(state, type, fname)
        return outcome if outcome.err?

        to_assign = outcome.state['to_assign']
        advancement = char.pf2_advancement

        result = Advancement::FeatGain.apply(char, fname, fdetails, :bucket => type, :to_assign => to_assign,
                                             :advancement => advancement)

        char.pf2_to_assign = to_assign
        char.pf2_advancement = advancement
        char.save

        said = Advancement::FeatGain.render(result[:messages])
        result[:after_save].each { |deferred| said.concat(Advancement::FeatGain.render(deferred.call)) }

        asides(Ok.new(:state => { 'feat' => fname, 'type' => type })
                 .with_message('pf2e.feat_set_ok', 'name' => fname, 'type' => type), said)
      end

      # Resolves a feat's or a class feature's choice: `{ 'option' => 'Animal Companion', 'value' => 'Wolf' }`,
      # with `source` (`feat` or `charclass`) where a name is ambiguous. Chargen applies it now; an open level
      # stages it for `advance/done`.
      def self.choose_option(char, args)
        found = Pf2e.validate_feat_choice(char, args['option'].to_s, args['source'].presence)
        return said_err(:no_choice, found) unless found.is_a?(Array)

        name, block = found
        matched = Pf2e.match_choice_option(char, name, block, args['value'].to_s)
        return said_err(:bad_option, Pf2e.describe_bad_choice_option(char, name, block)) unless matched

        said = Pf2e.resolve_feat_choice(char, name, block, matched, nil)

        asides(Ok.new(:state => { 'choice' => name, 'value' => matched })
                 .with_message('pf2e.choice_resolved', 'choice' => name, 'value' => matched), said)
      end

      def self.asides(outcome, texts)
        texts.reduce(outcome) { |so_far, text| so_far.with_ooc('pf2e.cg_step_text', 'text' => text) }
      end

      def self.said_err(code, text)
        Err.new(code, 'pf2e.cg_step_text', 'text' => text)
      end
    end
  end
end
