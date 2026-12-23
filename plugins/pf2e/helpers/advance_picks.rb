module AresMUSH
  module Pf2e

    # The level-up steps that need the live sheet as well as the draft: starting a level, spending one of its
    # feat slots, making the retrain it owes, and finishing it. `ChargenStep` runs each after its checks, so
    # the commands and the portal share them.
    #
    # Each answers an Ok whose messages are what the commands print, in order, or an Err. A message the helpers
    # already rendered travels as `pf2e.cg_step_text`. A feat's and a retrain's Ok name what was picked, for the
    # journal's words.
    module AdvancePicks

      # Opens the next level: stages what it gives into the draft and sets `advancing`. `ChargenStep`'s
      # `can_start` check has already asked whether the character may.
      def self.start(char)
        state = CharState.of(char)
        level = char.pf2_level + 1
        charclass = char.pf2_base_info['charclass']

        # What this level gives: the class table, with the specialty's own entry merged over it where there
        # is one.
        info = Advancement::Plan.for_level(state, level)

        # Staging the picks writes the draft this level will spend, and answers the lines telling the player
        # what is now theirs to choose.
        opened = Pf2e.assess_advancement(char, info)

        Ok.new(:state => { 'level' => level, 'charclass' => charclass })
          .with_ooc('pf2e.cg_step_text', 'text' => opened.join("%r%%%b"))
          .with_message('pf2e.advance_started', 'level' => level, 'charclass' => charclass)
      end

      # Spends one of the feat slots this level handed out: `{ 'type' => 'charclass', 'feat' => 'toughness' }`.
      #
      # The slot mechanics are Advancement::Feats and everything gaining a feat implies is
      # Advancement::FeatGain, which is also what a choice handing over a feat goes through. What is left
      # here is the questions that need the live sheet.
      def self.select_feat(char, args)
        type = args['type'].to_s.downcase
        typed = args['feat'].to_s
        found = Pf2e.get_feat_details(typed)

        return ChargenFeatPicks.said_err(:no_feat, Pf2e.feat_lookup_failure(typed, found)) if found.is_a?(String)

        fname, fdetails = found
        state = CharState.of(char)

        # The draft's questions first, so the most specific complaint wins.
        failure = Advancement::Feats.check_slot(state, type, typed, fdetails)
        return failure if failure

        blocked = sheet_block(char, fname, fdetails)
        return ChargenFeatPicks.said_err(:does_not_qualify, blocked) if blocked

        outcome = Advancement::Feats.spend_slot(state, type, fname)
        return outcome if outcome.err?

        # From here the draft hashes are handed to FeatGain to add to, then written once.
        to_assign = outcome.state['to_assign']
        advancement = char.pf2_advancement

        result = Advancement::FeatGain.apply(char, fname, fdetails, :bucket => type, :to_assign => to_assign,
                                             :advancement => advancement)

        char.pf2_to_assign = to_assign
        char.pf2_advancement = advancement
        char.save

        ChargenFeatPicks.asides(Ok.new(:state => { 'feat' => fname, 'type' => type })
                                  .with_message('pf2e.adv_feat_selected', 'feat' => fname, 'type' => type.gsub('charclass', 'class')),
                                said_by(result))
      end

      # Retrains the feat this level owes a retrain (a witch familiar taking over the familiar a basic feat
      # gave) into another, in the old feat's slot: `{ 'feat' => 'Reach Spell' }`. The replacement goes
      # through FeatGain like any feat this level takes, so its grants and choices open here; the old feat
      # leaves DraftSheet's feats, and the level's commit revokes it.
      def self.retrain(char, args)
        advancement = char.pf2_advancement
        owed = Array(advancement['retrains']).find { |one| one['to'].blank? }

        return Err.new(:none_owed, 'pf2e.retrain_none_owed') unless owed

        typed = args['feat'].to_s
        found = Pf2e.get_feat_details(typed)
        return ChargenFeatPicks.said_err(:no_feat, Pf2e.feat_lookup_failure(typed, found)) if found.is_a?(String)

        new_name, new_details = found
        old = Pf2e.get_feat_details(owed['from'])
        old_details = old.is_a?(Array) ? old[1] : {}

        failure = Retrain.check(owed, old_details, new_name, new_details)
        return failure if failure

        blocked = Retrain.sheet_block(char, owed, new_name, new_details)
        return ChargenFeatPicks.said_err(:does_not_qualify, blocked) if blocked

        owed['to'] = new_name

        # A feat another feat's choice gave (Natural Ambition's Familiar) takes the choice with it.
        made = Pf2e.recorded_choices(char).find { |_name, label, _level| label.to_s.casecmp?(owed['from']) }
        owed['choice'] = made.first if made

        to_assign = char.pf2_to_assign

        result = Advancement::FeatGain.apply(char, new_name, new_details, :bucket => owed['bucket'], :to_assign => to_assign,
                                             :advancement => advancement)

        char.pf2_to_assign = to_assign
        char.pf2_advancement = advancement
        char.save

        ChargenFeatPicks.asides(Ok.new(:state => { 'old' => owed['from'], 'new' => new_name })
                                  .with_message('pf2e.retrain_chosen', 'old' => owed['from'], 'new' => new_name),
                                said_by(result))
      end

      # Where each archetype pick's settled value sits in the draft, read back for the journal's words.
      ARCHETYPE_VALUES = {
        'specialty' => lambda { |to_assign| to_assign['archetype_specialty'] },
        'key ability' => lambda { |to_assign| to_assign['archetype key ability'] },
        'deity' => lambda { |to_assign| to_assign['archetype deity'] },
        'sanctification' => lambda { |to_assign| to_assign['archetype_sanctification'] }
      }.freeze

      # Settles one thing an archetype's Dedication left open: `{ 'type' => 'specialty', 'value' => 'Fury' }`.
      # Which values are legal is Advancement::ArchetypePicks; what the pick hands over (trained skills,
      # spellcasting, feats, features) needs the live character, and is said first.
      def self.archetype(char, args)
        type = args['type'].to_s.downcase
        outcome = Advancement::ArchetypePicks.set(CharState.of(char), type, args['value'].to_s.downcase)
        return outcome if outcome.err?

        to_assign = outcome.state['to_assign']
        handed = Advancement::ArchetypePicks.deliver(char, outcome.state, type)

        char.pf2_archetypeinfo = outcome.state['archetypes']
        char.pf2_to_assign = to_assign
        char.pf2_advancement = outcome.state['advancement']
        char.save

        said = Advancement::FeatGain.render(handed).map { |text| { 'key' => 'pf2e.cg_step_text', 'args' => { 'text' => text }, 'type' => 'ooc' } }

        Ok.new(:state => archetype_words(type, to_assign), :messages => said + outcome.messages)
      end

      # The pick, its archetype, and the value it settled; a specialty's choice names its specialty.
      def self.archetype_words(type, to_assign)
        words = { 'type' => type, 'archetype' => to_assign['archetype'] }

        return words.merge('value' => ARCHETYPE_VALUES[type].call(to_assign)) if ARCHETYPE_VALUES[type]

        _archetype, entry = Advancement::ArchetypePicks.pending_choice(to_assign, to_assign['archetype'])
        words.merge('value' => (entry || {})['choice'], 'specialty' => (entry || {})['specialty'])
      end

      # Finishes the level, then settles what comes after it: the companion's closing line, barding it has
      # outgrown, and the familiar and companion approvals the level opened. The Ok's state names each of those
      # as well as saying it, for the portal to word without the commands.
      def self.finish(char)
        # Worked out while the level is still open: once it commits, there is no draft to compare with.
        companion = Companion::Preview.closing_line(char)
        coming_off = Companion::Gear.coming_off_at_level(char)

        outcome = Pf2e.do_advancement(char)
        return outcome if outcome.err?

        outcome = outcome.with_message('pf2e.advance_done')
        outcome = outcome.with_ooc('pf2e.cg_step_text', 'text' => companion) if companion

        # Barding the companion has outgrown comes off with the level.
        Companion::Gear.settle!(Character[char.id])
        gear = coming_off.map { |item| { 'name' => Companion::Gear.wearer(Character[char.id])['name'], 'item' => item } }
        gear.each { |one| outcome = outcome.with_ooc('pf2e.companion_gear_came_off', one) }

        # A familiar gained this level, or a witch familiar taking over one, waits for staff approval.
        opened = Familiar.after_level!(Character[char.id])
        outcome = outcome.with_ooc('pf2e.cg_step_text', 'text' => opened) if opened

        # A companion gained this level waits for staff to approve its name, but not to stop the next level.
        named = Companion.after_level!(Character[char.id])
        outcome = outcome.with_ooc('pf2e.cg_step_text', 'text' => named) if named

        after = { 'companion' => companion, 'gear' => gear }.merge(opened ? familiar_opened(char) : {}).merge(named ? companion_opened(char) : {})

        Ok.new(:state => outcome.state.merge(after), :grants => outcome.grants, :messages => outcome.messages, :revocations => outcome.revocations)
      end

      # The familiar request a level opened, and where its patron is described when it approves one too.
      def self.familiar_opened(char)
        char = Character[char.id]

        { 'familiar_request' => Familiar.job(char)&.id, 'patron' => Familiar.patron?(char) ? Familiar.patron_wiki_url : nil }
      end

      def self.companion_opened(char)
        char = Character[char.id]

        { 'companion_request' => Companion.job(char)&.id, 'companion_named' => !Companion.name_of(char).nil? }
      end

      # What FeatGain said, then what the work it deferred until the draft was saved said.
      def self.said_by(result)
        said = Advancement::FeatGain.render(result[:messages])
        result[:after_save].each { |deferred| said.concat(Advancement::FeatGain.render(deferred.call)) }
        said
      end

      # Why the live sheet refuses a feat for this level, as a rendered message, or nil. Asked in this order.
      def self.sheet_block(char, fname, fdetails)
        if Advancement::FeatGain.dedication?(fdetails) && !Pf2e.dedication_archetype_ready?(char)
          return t('pf2e.adv_dedication_requires_archetype_feats')
        end

        # No double-dipping on the base class or an archetype already held, per Paizo RAW.
        return t('pf2e.does_not_qualify') unless Pf2e.dedication_allowed?(char, fdetails)

        # One pet or familiar.
        return Familiar.block_message(char) if Familiar.blocks?(char, fdetails)

        # One animal companion, and no bonded animal beside it.
        return Companion.block_message(char, fdetails) if Companion.blocks?(char, fdetails)

        # Already held, and if so may it be taken again at the level being gained?
        repeat = Pf2e.feat_repeat_block(char, fname, fdetails, nil, char.pf2_level + 1)
        return repeat if repeat

        prereqs = fdetails['prereq']

        if prereqs && !Pf2e.meets_prereqs?(char, prereqs, char.pf2_level + 1)
          return Pf2e.explain_feat_block(char, fdetails) || t('pf2e.feat_fails_prereq')
        end

        # Another class's or ancestry's feat (or a lineage feat past level 1). `prereq` doesn't say whose a
        # feat is - `assoc_charclass` and `assoc_ancestry` do - so this asks the same question as the
        # eligible-feat lists, at the level being gained, and a feat advance/info doesn't list is refused.
        # It also refuses a feat whose skill choice has nothing left to pick, which explain_feat_block names.
        return nil if Pf2e.can_take_feat_details?(char, fname, fdetails, char.pf2_level + 1)

        Pf2e.explain_feat_block(char, fdetails, fname) || t('pf2e.does_not_qualify')
      end
    end
  end
end
