module AresMUSH
  module Pf2e

    def self.level_key?(key)
      key_str = key.to_s.downcase

      key_str == 'cantrip' || Pf2emagic.any_rank?(key_str) || key_str.match?(/\A-?\d+\z/)
    end

    def self.wrap_magic_assign(to_assign, key, base_class_key)
      existing = to_assign[key]
      return if existing.nil?
      return if existing.is_a?(Hash) && existing.keys.any? { |k| k.to_s.casecmp?(base_class_key) }

      if existing.is_a?(Hash)
        if existing.keys.all? { |k| level_key?(k) }
          to_assign[key] = { base_class_key => existing }
        end
      else
        to_assign[key] = { base_class_key => existing }
      end
    end

    def self.wrap_adv_magic_stats(advancement, base_class_key)
      existing = advancement['magic_stats']
      return if existing.nil?
      return if existing.is_a?(Hash) && existing.keys.any? { |k| k.to_s.casecmp?(base_class_key) }

      if existing.is_a?(Hash)
        stat_keys = %w(
          spell_abil
          tradition
          spells_per_day
          repertoire
          spellbook
          signature
          signature_spells
          signature_spell
          focus_spell
          focus_cantrip
          innate_spell
          addrepertoire
          choice_repertoire
          addspellbook
          divine_font
        )

        if existing.keys.any? { |k| stat_keys.include?(k.to_s) }
          advancement['magic_stats'] = { base_class_key => existing }
        end
      end
    end

    def self.stage_feat_magic_stats(char, feat_name, feat_details, to_assign, advancement)
      return [] if !feat_details.is_a?(Hash)

      magic_stats = feat_details['magic_stats']

      return [] if !magic_stats.is_a?(Hash) || magic_stats.empty?
      return [] if !AresMUSH.const_defined?("Pf2emagic")

      magic_stats = resolve_caster_type_stats(char, magic_stats)

      return [] if magic_stats.empty?

      base_class_key = char.pf2_base_info['charclass']
      assessed = PF2Magic.assess_magic_stats(char, magic_stats)

      advancement['magic_stats'] ||= {}
      wrap_adv_magic_stats(advancement, base_class_key)

      stats = assessed['magic_stats'] || {}
      feat_stats, class_stats = split_feat_magic(stats, FEAT_KEYED_MAGIC_STATS)

      advancement['magic_stats'][feat_name] = add_feat_innate(advancement['magic_stats'][feat_name], feat_stats) unless feat_stats.empty?

      unless class_stats.empty?
        advancement['magic_stats'][base_class_key] =
          merge_magic_stats(advancement['magic_stats'][base_class_key], class_stats)
      end

      magic_options = assessed['magic_options'] || {}

      magic_options.each_pair do |option, slots|
        wrap_magic_assign(to_assign, option, base_class_key)
        to_assign[option] ||= {}

        if FEAT_KEYED_MAGIC_OPTIONS.include?(option.to_s)
          to_assign[option][feat_name] = slots
        else
          to_assign[option][base_class_key] =
            merge_spell_slots(to_assign[option][base_class_key], slots)
        end
      end

      magic_options.keys.sort
    end

    FEAT_KEYED_MAGIC_STATS = %w(innate_spell)
    FEAT_KEYED_MAGIC_OPTIONS = %w(innate)

    def self.split_feat_magic(stats, feat_keys)
      feat_stats = stats.select { |key, _value| feat_keys.include?(key.to_s) }
      class_stats = stats.reject { |key, _value| feat_keys.include?(key.to_s) }

      [ feat_stats, class_stats ]
    end

    # A feat's innate spells staged on top of the ones it already staged this level, so a choice
    # making two picks - Celestial Magic's two spells - grants both rather than the second alone.
    def self.add_feat_innate(existing, added)
      before = existing.is_a?(Hash) ? existing['innate_spell'] : nil
      after = added['innate_spell']

      return added unless before.is_a?(Hash) && after.is_a?(Hash)

      # Open slots are each a pick still to make, so only named spells are merged.
      seen = []
      names = (Array(before['name']) + Array(after['name'])).select do |name|
        key = name.to_s.downcase
        next true if key == 'open'

        seen.include?(key) ? false : (seen << key)
      end

      existing.merge(added).merge('innate_spell' => after.merge('name' => names))
    end

    def self.merge_magic_stats(existing, added)
      return added unless existing.is_a?(Hash)
      return existing unless added.is_a?(Hash)

      added.each_with_object(existing.dup) do |(key, value), merged|
        current = merged[key]

        merged[key] = if current.is_a?(Hash) && value.is_a?(Hash)
          current.merge(value)
        elsif current.is_a?(Array) && value.is_a?(Array)
          current + value
        else
          value
        end
      end
    end

    def self.merge_spell_slots(existing, added)
      return added if existing.nil?
      return existing if added.nil?

      if existing.is_a?(Hash) && added.is_a?(Hash)
        added.each_with_object(existing.dup) do |(level, slots), merged|
          merged[level] = Array(merged[level]) + Array(slots)
        end
      elsif existing.is_a?(Array) && added.is_a?(Array)
        existing + added
      else
        added
      end
    end

    def self.magic_option_messages(options)
      innate, rest = Array(options).map(&:to_s).uniq.partition { |option| option.casecmp?('innate') }

      msg = []
      msg << t('pf2e.adv_item_magic', :options => rest.sort.join(" and ")) unless rest.empty?
      # advance/start's notice, which can name the command; the review screen's message can't.
      msg << t('pf2e.adv_start_innate_spells') unless innate.empty?

      msg
    end

    def self.archetype_key?(key)
      archetypes = Global.read_config('pf2e_archetype')&.keys || []
      archetypes.any? { |arch| arch.to_s.casecmp?(key.to_s) }
    end


    def self.open_skill_token?(value)
      token = value.to_s.strip.downcase
      token == 'open' || token == 'open lore' || token == 'open untrained' || token == 'open lore untrained'
    end

    def self.untrained_only_token?(value)
      token = value.to_s.strip.downcase
      token == 'open untrained' || token == 'open lore untrained'
    end

    def self.pending_skill_names(to_assign, advancement)
      entries = []
      entries += Array(to_assign['raise skill'])
      entries += Array(advancement['raise skill'])

      entries = entries.compact.map { |entry| entry.to_s.strip }.reject(&:empty?)
      entries.reject! { |entry| open_skill_token?(entry) }
      entries.map(&:downcase)
    end

    def self.merge_raise_skill_entries(existing, additions)
      list = if existing.is_a?(Array)
        existing.dup
      elsif existing.nil?
        []
      else
        [existing]
      end

      list += Array(additions)
      list = list.compact.map { |entry| entry.to_s.strip }.reject(&:empty?)

      seen = {}
      result = []
      list.each do |entry|
        if open_skill_token?(entry)
          result << entry
          next
        end

        key = entry.to_s.downcase
        next if seen[key]

        seen[key] = true
        result << entry
      end

      result
    end

    # Which of the four skill markers a restriction asks for. A slot can be limited to a Lore,
    # to something the character is untrained in, or both - and Advancement::Raises reads the
    # same vocabulary to decide what may spend it.
    SKILL_SLOT_TOKENS = {
      [ false, false ] => 'open',
      [ false, true ] => 'open untrained',
      [ true, false ] => 'open lore',
      [ true, true ] => 'open lore untrained'
    }.freeze

    def self.add_open_skill_slot(to_assign, advancement, lore=false, untrained_only=false)
      token = SKILL_SLOT_TOKENS[[ !!lore, !!untrained_only ]]
      delta = [ Slots.open('raise skill', :token => token) ]

      # A scalar left over from an older shape is folded into the list by Slots.open.
      to_assign.replace(Slots.apply(to_assign, delta))
      advancement.replace(Slots.apply(advancement, delta))
    end

    # Trains each of `skills`, or hands back an open slot where it cannot.
    #
    # Three outcomes, counted separately because they are three different things to say:
    # `assigned` trained outright, `free_count` for a grant that was a player's choice all along
    # (the literal `open`/`choice` tokens the shipped feats use, such as Natural Skill's two), and
    # `open_count`/`open_lore_count` for a named skill the character already has or is about to
    # get, which PF2e turns into a free pick rather than wasting.
    def self.add_training_skills(char, skills, to_assign, advancement)
      cleaned = Array(skills).map { |s| s.to_s.strip }.reject(&:empty?)
      return { assigned: [], duplicates: [], free_count: 0, open_count: 0, open_lore_count: 0 } if cleaned.empty?

      pending = pending_skill_names(to_assign, advancement)
      assigned = []
      duplicates = []
      free_count = 0
      open_count = 0
      open_lore_count = 0

      cleaned.each do |skill|
        # Not a skill name at all: the feat grants a skill of the player's choice. Counted before
        # the checks below, which would otherwise read it as a skill literally called "open" and
        # call the second one a duplicate of the first.
        if OPEN_SKILL_VALUES.include?(skill.to_s.downcase)
          free_count += 1
          next
        end

        normalized = skill.to_s.downcase
        already_trained = Pf2eSkills.get_skill_prof(char, skill).to_s.downcase != 'untrained'
        already_pending = pending.include?(normalized)

        if already_trained || already_pending
          duplicates << skill

          if lore_skill?(skill)
            open_lore_count += 1
          else
            open_count += 1
          end
          next
        end

        assigned << skill
        pending << normalized
      end

      if assigned.any?
        to_assign['raise skill'] = merge_raise_skill_entries(to_assign['raise skill'], assigned)
        advancement['raise skill'] = merge_raise_skill_entries(advancement['raise skill'], assigned)
      end

      # A free pick was never restricted to anything, so it opens an unrestricted slot.
      free_count.times { add_open_skill_slot(to_assign, advancement, false, false) }
      open_count.times { add_open_skill_slot(to_assign, advancement, false, true) }
      open_lore_count.times { add_open_skill_slot(to_assign, advancement, true, true) }

      { assigned: assigned, duplicates: duplicates, free_count: free_count, open_count: open_count,
        open_lore_count: open_lore_count }
    end

    # The message for the skills add_training_skills found already trained, or nil when there were
    # none. `item` is what granted them - "Changeling Lore feat", "deity".
    def self.duplicate_skill_message(result, item)
      duplicates = Array(result[:duplicates])

      return nil if duplicates.empty?

      [ 'pf2e.adv_duplicate_skill_open',
        { :item => item, :skills => Pf2emagic.join_with_and(duplicates), :count => duplicates.size } ]
    end

    # A feat that adds a repertoire spell of each rank the character can cast (Deep Lore, Greater
    # Mental Evolution) adds one more at each rank a later level opens. Returns the messages.
    def self.open_each_rank_picks(char, to_assign, advancement)
      feats = Global.read_config('pf2e_feats') || {}
      held = DraftSheet.of(char).feat_names.uniq { |name| name.to_s.downcase }

      givers = held.each_with_object({}) do |name, found|
        key = feats.keys.find { |k| k.to_s.casecmp?(name.to_s) }
        count = key ? ((feats[key] || {})['magic_stats'] || {})['repertoire_each_rank'].to_i : 0

        found[key] = count if count.positive?
      end

      return [] if givers.empty?

      charclass = char.pf2_base_info['charclass']
      committed = ((char.magic&.spells_per_day || {})[charclass] || {}).keys
      ranks = new_spell_ranks(committed, (advancement['magic_stats'] || {})['spells_per_day'])

      return [] if ranks.empty?

      per_rank = givers.values.sum

      pool = (to_assign['repertoire'] || {}).each_with_object({}) { |(rank, picks), out| out[rank.to_s] = picks }
      ranks.each { |rank| pool[rank] = Array(pool[rank]) + Array.new(per_rank, 'open') }
      to_assign['repertoire'] = pool

      ranks.map do |rank|
        t('pf2e.adv_each_rank_repertoire', :feats => givers.keys.sort.join(' and '),
          :rank => Pf2emagic.rank_label(rank))
      end
    end

    # The spell ranks a level's slots reach that the character had no slots at before, as strings.
    def self.new_spell_ranks(committed, staged)
      return [] unless staged.is_a?(Hash)

      held = Array(committed).map(&:to_s)

      staged.keys.map(&:to_s).reject { |rank| rank.casecmp?('cantrip') || rank.to_i.zero? || held.include?(rank) }
            .sort_by(&:to_i)
    end

    # What advancing to the next level offers, as the messages telling the player what to pick.
    #
    # The level block's own keys are Advancement::Opens, a row each. What is left here is the three
    # things that come from the character rather than from the table: the choices a feat or feature
    # carries, and the level clauses an earlier pick deferred to this level.
    #
    # Whether the character may start the level is `ChargenStep`'s `can_start` check, asked before this runs.
    def self.assess_advancement(char, info)
      to_assign, advancement, pairs = Advancement::Opens.all(char, info)

      # A nil key means the row rendered its own sentence, which some of them must: the magic
      # options are assembled from the caster's own stat block rather than named by a locale key.
      return_msg = pairs.map { |(key, args)| key.nil? ? args.to_s : t(key, **(args || {})) }

      # Feat choices this level opens.
      granted_choice_names(info).each do |name|
        block = find_choice_block(char, name)
        count = choice_count(char, block)

        next if count < 1

        open_feat_choice(to_assign, name, count)
        summary = block ? choice_summary(block) : 'eligible option'

        return_msg << t('pf2e.adv_item_feat_choice', :choice => name, :summary => with_article(summary))
      end

      # Repeat picks on feats they hold that come due at this level, such as Cauldron's formula at 4th.
      DraftSheet.of(char).feat_names.uniq.each do |feat|
        found = get_feat_details(feat)
        next if found.is_a?(String)

        level_choices_due(found[1], char.pf2_level + 1).each do |name, block|
          count = choice_count(char, block)

          next if count < 1

          open_feat_choice(to_assign, name, count)

          return_msg << t('pf2e.adv_item_feat_choice', :choice => name, :summary => with_article(choice_summary(block)))
        end
      end

      return_msg.concat(open_each_rank_picks(char, to_assign, advancement))

      # Fold in anything an earlier feat choice deferred to this level, such as Canny Acumen.
      new_level = char.pf2_level + 1

      deferred_choice_grants(char, new_level).each do |choice_name, label, grants|
        next unless grants.is_a?(Hash)

        advancement['grants'] ||= {}
        advancement['grants']["#{choice_name} (#{label}, level #{new_level})"] = grants

        return_msg << t('pf2e.adv_deferred_choice', :choice => "#{choice_name} (#{label})", :level => new_level)
      end

      # Level clauses on feats they already hold, such as Weapon Proficiency going to expert at 11.
      deferred_feat_grants(char, new_level).each do |feat, lvl, grants|
        next unless grants.is_a?(Hash)

        magic, rest = Advancement::LevelClauses.split(grants)

        unless rest.empty?
          advancement['grants'] ||= {}
          advancement['grants']["#{feat} (level #{lvl})"] = rest
        end

        return_msg.concat(Advancement::FeatGain.render(
          Advancement::LevelClauses.archetype_magic(char, feat, magic, to_assign, advancement)))

        return_msg << t('pf2e.adv_deferred_feat', :feat => feat, :level => lvl)
      end

      char.update(pf2_to_assign: to_assign)
      char.update(pf2_advancement: advancement)
      char.update(advancing: true)

      return_msg
    end

    # Finishes the open level: an Err naming what's still to choose, or an Ok whose messages are what finishing
    # it wrote, in the kind of line each is printed as.
    def self.do_advancement(char)
      # Make sure they don't have anything left to choose.
      messages = advancement_messages(char)
      return Err.new(:outstanding, 'pf2e.cg_step_text', 'text' => messages.join("%r")) if messages

      to_process = char.pf2_advancement

      # The level this advancement completes.
      new_level = char.pf2_level + 1
      outcome = Ok.new(:state => { 'level' => new_level })

      # What each draft key writes to the sheet is Advancement::Apply, a row per key. The writes are
      # collected and saved once at the end rather than one attribute at a time.
      Advancement::Apply.all(char, to_process, :charclass => char.pf2_base_info['charclass']).each do |(key, args, kind)|
        outcome = case kind
                  when :failure then outcome.with_failure(key, args || {})
                  when :ooc then outcome.with_ooc(key, args || {})
                  else outcome.with_plain(key, args || {})
                  end
      end

      # Record what was chosen against the level it was chosen at.
      to_assign = char.pf2_to_assign

      entry = { 'advancement' => to_process }
      entry['archetype'] = to_assign['archetype'] if to_assign['archetype']
      entry['archetype_specialty'] = to_assign['archetype_specialty'] if to_assign['archetype_specialty']
      entry['archetype_specialty_choice'] = to_assign['archetype specialty choice'] if to_assign['archetype specialty choice']

      if to_assign['feat_choices'].is_a?(Hash) && !to_assign['feat_choices'].empty?
        entry['feat_choices'] = to_assign['feat_choices']
      end

      tracker = char.pf2_level_tracker || {}
      tracker[new_level.to_s] = (tracker[new_level.to_s] || {}).merge(entry)
      char.pf2_level_tracker = tracker

      # Update level.
      char.pf2_level = new_level

      # Out of advancement mode, but the draft stays for one more step: the commit below diffs
      # against it, and a feat handed over while applying this level's grants lands there.
      char.advancing = false

      char.save

      # A feat a held feat hands over once its prerequisites are met, which this level may have met. It
      # lands in the draft, so the commit below records it as this level's.
      Pf2e::EligibleFeats.settle!(char, nil).each do |message|
        outcome = outcome.with_plain('pf2e.cg_step_text', 'text' => message)
      end

      # The single commit point for a level-up: everything this advancement produced becomes
      # one level_up transaction attributed to the level just gained, XP spend included.
      Pf2e::Ledger.commit_level_up!(char, new_level)

      # The level is finished, so a feat taken in it hands over its item now, and an item they hold
      # already keeps their level.
      Pf2e::BoundItems.settle!(Character[char.id])

      # History now, so the draft goes.
      char.update(:pf2_to_assign => {})
      char.update(:pf2_advancement => {})

      outcome
    end

    # What the review screen says is still outstanding, and the gate advance/done checks.
    #
    # Which picks are open is Advancement::Outstanding's table; this renders what it returns. One
    # message needs the character to describe itself - the summary of what a feat's choice may be
    # drawn from - so that lookup happens here rather than in the pure table.
    def self.advancement_messages(char)
      msg = advancement_items(char).map { |(key, args)| t(key, **args.transform_keys(&:to_sym)) }

      return nil if msg.empty?

      msg
    end

    # What's outstanding as [ locale key, args ] pairs, ready to render: the review screen and the portal's
    # Level Advancement tab each render them in their own way.
    def self.advancement_items(char)
      advancement_kinds(char).flat_map(&:last)
    end

    # The same pairs grouped by the kind of pick, as [ kind, pairs ], for the tab to put a control beside each.
    def self.advancement_kinds(char)
      # Only the draft and the config, not a folded sheet: this runs on every review screen and at
      # every advance/done, and Outstanding reads nothing else but the familiar's missing details.
      state = CharState.build({ 'to_assign' => char.pf2_to_assign, 'advancement' => char.pf2_advancement })

      # A familiar's details live on the character, not in the draft, so they are read here for
      # Outstanding to judge.
      missing = Familiar.unfinished(char)
      state = state.merge('familiar_missing' => missing, 'familiar_pet' => !missing.empty? && Familiar::Choices.plain_pet?(char))

      Advancement::Outstanding.messages_by_kind(state).map do |kind, pairs|
        [ kind, pairs.map { |(key, args)| [ key, args.key?('choice') ? args.merge('summary' => choice_pending_summary(char, args['choice'])) : args ] } ]
      end
    end

    # What a feat's open choice is drawn from, in words: "a skill", "a lore". Falls back to a
    # neutral phrase for a choice whose block cannot be found, so the player is still told they
    # owe a pick.
    def self.choice_pending_summary(char, name)
      block = find_choice_block(char, name)

      with_article(block ? choice_summary(block) : 'eligible option')
    end

    def self.merge_combat_stats(existing_stats, added_stats)
      existing = existing_stats || {}
      added = added_stats || {}

      merged = {}

      (existing.keys | added.keys).each do |key|
        existing_value = existing[key]
        added_value = added[key]

        merged[key] =
          if existing_value.is_a?(Hash) && added_value.is_a?(Hash)
            merge_combat_stats(existing_value, added_value)
          elsif prof_rank(existing_value) || prof_rank(added_value)
            higher_prof(existing_value, added_value)
          elsif added_value.nil?
            existing_value
          else
            added_value
          end
      end

      merged
    end

    def self.prof_rank(value)
      return nil if value.nil?

      {
        'untrained' => 0,
        'trained' => 1,
        'expert' => 2,
        'master' => 3,
        'legendary' => 4
      }[value.to_s.downcase]
    end

    def self.higher_prof(left, right)
      left_rank = prof_rank(left)
      right_rank = prof_rank(right)

      return right if left_rank.nil?
      return left if right_rank.nil?

      left_rank >= right_rank ? left.to_s.downcase : right.to_s.downcase
    end

    # Kept for callers outside the advance/option path. The rule itself lives in
    # Advancement::Options, so the gate and the apply side cannot drift apart again.
    def self.valid_class_option?(char, feature, option)
      saves = (char.combat && char.combat.saves) || {}

      Advancement::Options.allowed?({ 'saves' => saves }, feature, option)
    end

  end
end
