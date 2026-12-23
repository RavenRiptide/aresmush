module AresMUSH
  module Pf2e

    # A level-up's spell picks: a spell for a spellbook or repertoire (the class's own or an archetype's), a
    # signature spell, an innate spell, and the one spell a spontaneous caster may swap each level. `ChargenStep`
    # runs each after its checks, so `advance/spell`, `advance/swapspell`, and the portal share them.
    #
    # Each answers an Ok whose state names the pick, for the journal's words, and whose message is what the
    # commands print, or an Err. A refusal the magic helpers render themselves travels as `pf2e.cg_step_text`.
    module AdvanceSpellPicks

      # `{ 'type' => 'repertoire', 'rank' => '1', 'spell' => 'Fear' }`, with `class` to name an archetype's list
      # and `old` for a spell this level already picked that the new one replaces.
      def self.spell(char, args)
        judged = judge(char, args)
        return judged if judged.err?

        plan = judged.state['call'].call(args['spell'].to_s.strip)
        return plan if plan.err?

        plan.state['innate'] ? write_innate(char, plan.state) : write_spell(char, plan.state)
      end

      # The rule a spell for this pick is judged by, worked out once: an Ok whose `call` takes a spell's name (and,
      # for a caller asking about many, the pool to look it up in) and answers the plan for writing it, or the Err
      # saying why not. `for_class` is the list's class and `max_rank` the highest rank it has slots for. The Err
      # here says the pick itself can't be made. Nothing is saved.
      def self.judge(char, args)
        type = args['type'].to_s.downcase
        level = rank_of(args['rank'])
        old_value = args['old'].to_s.strip.presence
        magic_class = args['class'].to_s.strip.presence && InputFormatter.titlecase_arg(args['class'].to_s.strip)
        charclass = char.pf2_base_info['charclass']

        # Where the pick lands: whose list, the entries in it, and the rank they live under.
        found = Advancement::SpellSlots.resolve(CharState.of(char), :type => type, :rank => level, :magic_class => magic_class,
                                                :charclass => charclass)
        return found if found.err?

        for_class = found.state['class_key'] || charclass
        max_rank = Pf2e.preview_max_spell_rank(char, for_class)

        # Only a spellbook has entries reserved at a rank, so only a spellbook can be full while something is
        # still open, and the restriction lookup is worth doing only then.
        restriction = type == 'spellbook' ? Pf2emagic.advancement_restriction_at(char, for_class, level) : nil
        eligible = restriction ? Pf2emagic.restricted_spell_list(char, for_class, restriction['name'], level) : []
        facts = nil

        call = lambda do |value, pool = nil|
          full = type == 'spellbook' &&
                 Advancement::SpellSlots.rank_full?(found.state['list'], value, restriction ? restriction['count'] : 0, eligible)
          spent = Advancement::SpellSlots.spend_from_pool(found.state, :full => full, :rank => level, :max_rank => max_rank)
          next spent if spent.err?
          next innate_plan(char, spent.state, level, value, old_value, pool) if type == 'innate'

          facts ||= spell_check_facts(char, type, for_class)
          list_plan(char, spent.state, :type => type, :level => level, :value => value, :old_value => old_value, :pool => pool,
                    :for_class => for_class, :charclass => charclass, :facts => facts)
        end

        Ok.new(:state => { 'call' => call, 'for_class' => for_class, 'max_rank' => max_rank })
      end

      # A spell for a spellbook, a repertoire, or a signature: the slot deltas, and the words for the journal.
      def self.list_plan(char, found, type:, level:, value:, old_value:, pool:, for_class:, charclass:, facts:)
        class_key = found['class_key']
        list = found['list']

        entry = Advancement::SpellSlots.entry_to_fill(list, old_value, type)
        return entry if entry.err?

        old = entry.state['token']

        choice = with_previewed_tradition(char, for_class) do
          type == 'signature' ? known_spell_choice(char, for_class, value) : Pf2emagic.check_spell(char, for_class, level, value, true, nil, pool)
        end
        return said_err(:spell_refused, choice) if choice.is_a?(String)

        spell = choice[0]

        # The rules a spell pick has to satisfy, from the one place chargen asks them too.
        adapted = with_previewed_tradition(char, for_class) { Pf2emagic.adapted_spell?(char, for_class, spell) }
        failure = Pf2emagic::SpellPick.check(
          facts.merge('rank' => level, 'spell' => spell, 'details' => choice[1] || {}, 'adapted' => adapted, 'picks' => list))
        return failure if failure

        # Spending the slot and recording the spell, as slot deltas. An any-rank slot pays, and the spell lands
        # under the rank it actually is; otherwise `old` is 'open' for a new pick, or the spell being replaced.
        path = lambda { |rank| [ type, class_key, rank ].compact }
        deltas = if found['from_pool']
                   [ Slots.consume(path.call(found['list_key'])), Slots.add(path.call(level), [ spell ]) ]
                 else
                   [ Slots.fill(path.call(found['list_key']), spell, :tokens => [ old ]) ]
                 end

        updated = Slots.apply(char.pf2_to_assign, deltas)
        return updated if updated.is_a?(Err)

        Ok.new(:state => { 'type' => type, 'class_key' => class_key, 'to_assign' => updated, 'spell' => spell,
                           'old' => old.to_s.casecmp?('open') ? nil : old, 'list' => list_word(char, type, class_key, charclass) })
      end

      def self.write_spell(char, plan)
        type = plan['type']
        updated = plan['to_assign']

        # The draft mirrors the pool for this list, which is what advance/done reads.
        advancement = char.pf2_advancement
        mirror = [ type, plan['class_key'] ].compact
        Slots.write(advancement, mirror, Slots.read(updated, mirror))

        char.pf2_advancement = advancement
        char.pf2_to_assign = updated
        char.save

        Ok.new(:state => { 'kind' => type == 'signature' ? 'signature' : 'spell', 'spell' => plan['spell'], 'old' => plan['old'],
                           'list' => plan['list'] })
          .with_message('pf2e.add_ok', 'item' => plan['spell'], 'list' => type)
      end

      # Every spell the pick would take that the filter leaves, sorted by name, each asked of the rule the pick
      # runs: an Array of `{ 'name', 'rank' }`, or the Err saying the pick isn't open. A rank of `any` is a slot of any
      # rank, which lists each spell at its own rank, up to the highest the slot reaches.
      def self.candidates(char, args, filter = '')
        return any_rank_candidates(char, args, filter) if args['rank'].to_s.casecmp?('any')

        judged = judge(char, args)
        return judged if judged.err?

        type = args['type'].to_s.downcase
        rank = rank_of(args['rank'])
        for_class = judged.state['for_class']
        pool = candidate_pool(char, type, for_class, rank)
        names = type == 'signature' ? signature_names(char, for_class, rank, filter, pool) : ChargenOptions.spell_pool(pool, rank, filter)

        names.select { |name| judged.state['call'].call(name, type == 'signature' ? nil : pool).ok? }
             .map { |name| { 'name' => name, 'rank' => rank } }
      end

      # The spells a pick looks a name up in: what an innate grant may be, every spell for a signature, and the
      # class's pickable spells otherwise.
      def self.candidate_pool(char, type, for_class, rank)
        case type
        when 'innate' then Pf2emagic.find_common_spells(char)
        when 'signature' then Global.read_config('pf2e_spells') || {}
        else Pf2emagic.pickable_spells(char, for_class, rank)
        end
      end

      # A signature marks a spell already in the repertoire at that rank, counting this level's picks.
      def self.signature_names(char, for_class, rank, filter, pool)
        Array(known_for(char, 'signature', for_class)[rank]).map(&:to_s)
          .reject { |name| name.blank? || name.casecmp?('open') }.uniq
          .select { |name| ChargenOptions.matches?(filter, name, (pool[name] || {})['traits']) }.sort
      end

      # An any-rank slot's spells: each spell at its own rank, from 1st up to the highest the slot reaches.
      def self.any_rank_candidates(char, args, filter)
        judged = judge(char, args.merge('rank' => '1'))
        return judged if judged.err?

        top = [ judged.state['max_rank'].to_i, any_rank_cap(char, args, judged.state['for_class']) ].compact.min
        (1..top).flat_map do |rank|
          found = candidates(char, args.merge('rank' => rank.to_s), filter)
          found.is_a?(Err) ? [] : found.select { |row| Global.read_config('pf2e_spells', row['name'], 'base_level').to_i == rank }
        end.sort_by { |row| [ row['name'], row['rank'].to_i ] }
      end

      def self.any_rank_cap(char, args, for_class)
        pool = (char.pf2_to_assign || {})[args['type'].to_s.downcase]
        entries = pool.is_a?(Hash) && pool[for_class].is_a?(Hash) ? pool[for_class] : pool
        key = Advancement::SpellSlots.any_rank_key(entries)

        key ? Pf2emagic.any_rank_cap(key) : nil
      end

      # `{ 'type' => 'repertoire', 'rank' => '1', 'old' => 'Alarm', 'new' => 'Fear' }`: trades one spell in a
      # spontaneous caster's repertoire for another. The swap waits in the draft, and advance/done makes it.
      def self.swap(char, args)
        judged = swap_judge(char, args)
        return judged if judged.err?

        plan = judged.state['call'].call(args['new'].to_s.strip)
        return plan if plan.err?

        advancement = char.pf2_advancement || {}
        advancement['repertoire_swap'] = { 'level' => plan.state['rank'], 'old' => plan.state['old'], 'new' => plan.state['new'] }
        char.update(:pf2_advancement => advancement)

        Ok.new(:state => plan.state.slice('old', 'new'))
          .with_message('pf2e.swapspell_ok', 'old' => plan.state['old'], 'new' => plan.state['new'], 'level' => plan.state['rank'])
      end

      # The rule a swap's new spell is judged by, as `judge` gives one for a list: `call` takes the new spell's
      # name and a pool, and answers `{ old, new, rank }` or the Err.
      def self.swap_judge(char, args)
        magic = char.magic
        return Err.new(:not_caster, 'pf2emagic.not_caster') unless magic

        charclass = char.pf2_base_info['charclass']
        return Err.new(:repertoire_only, 'pf2e.swapspell_repertoire_only') unless Pf2emagic.get_caster_type(charclass) == 'spontaneous'

        rank = rank_of(args['rank'])
        old_spell = spell_named(args['old'])
        return old_spell if old_spell.is_a?(Err)

        held = Array(((magic.repertoire || {})[charclass] || {})[rank])
        known = Array((Pf2e.preview_repertoire(char, charclass)[charclass] || {})[rank])
        locked = locked_spells(char)
        already = !!(char.pf2_advancement || {})['repertoire_swap']

        call = lambda do |value, pool = nil|
          # The new spell goes through the caster's own check, which knows their tradition and what ranks they
          # can reach.
          choice = Pf2emagic.check_spell(char, charclass, rank, value, true, old_spell, pool)
          next said_err(:spell_refused, choice) if choice.is_a?(String)

          swapped = Advancement::Repertoire.swap(held, old_spell, choice[0], :locked => locked, :already_swapped => already,
                                                 :known => held + known)
          next swapped if swapped.is_a?(Err)

          Ok.new(:state => { 'old' => old_spell, 'new' => choice[0], 'rank' => rank })
        end

        Ok.new(:state => { 'call' => call, 'charclass' => charclass, 'rank' => rank })
      end

      # The spells a swap could bring in for `old` at the rank, each asked of the swap's rule.
      def self.swap_candidates(char, rank, old, filter = '')
        judged = swap_judge(char, 'rank' => rank, 'old' => old)
        return judged if judged.err?

        rank = judged.state['rank']
        pool = Pf2emagic.pickable_spells(char, judged.state['charclass'], rank)

        ChargenOptions.spell_pool(pool, rank, filter).select { |name| judged.state['call'].call(name, pool).ok? }
      end

      # 'cantrip' for rank 0, and the rank as written otherwise.
      def self.rank_of(rank)
        rank.to_s.strip.to_i.zero? ? 'cantrip' : rank.to_s.strip
      end

      # What the player calls the list: their class's own, as chargen names it, or an archetype's by name.
      def self.list_word(char, type, class_key, charclass)
        return "#{class_key} #{type}" if class_key && !class_key.to_s.casecmp?(charclass.to_s)

        %w(spellbook repertoire).include?(type) ? ChargenMagicPicks.list_word(char, charclass) : type
      end

      def self.said_err(code, text)
        Err.new(code, 'pf2e.cg_step_text', 'text' => text)
      end

      # ------------------------------------------------------------------------------
      # A spell for a list
      # ------------------------------------------------------------------------------

      # A level that grants a new spellcasting source does not grant it until `advance/done`, so a spell picked
      # for it during the level has no tradition to be measured against yet. The tradition the level will grant
      # stands in for the duration of the check, on the in-memory magic object only: nothing here saves it, and
      # the ensure puts it back whatever happens. Both lookups ignore case, as every other name a player types.
      def self.with_previewed_tradition(char, class_for_spell)
        magic = char.magic

        return yield unless class_for_spell && magic
        return yield if magic.tradition.keys.any? { |key| key.to_s.casecmp?(class_for_spell.to_s) }

        previews = Pf2e.preview_magic_tradition(char) || {}
        source = previews.keys.find { |key| key.to_s.casecmp?(class_for_spell.to_s) }

        return yield unless source && previews[source]

        magic.tradition = magic.tradition.merge(source => previews[source])

        begin
          yield
        ensure
          magic.tradition = magic.tradition.reject { |key, _| key.to_s.casecmp?(source.to_s) }
        end
      end

      # A signature marks a spell the character already knows, so the name is looked up among every spell (a
      # granted one may be uncommon), and whether they know it is left to SpellPick.
      def self.known_spell_choice(char, class_for_spell, value)
        hash = Global.read_config('pf2e_spells')
        match = hash.keys.select { |name| name.casecmp?(value) }

        return Pf2emagic.no_such_spell_message(value, hash) if match.empty?
        return t('pf2emagic.multiple_matches', :item => 'spell') if match.size > 1
        return t('pf2emagic.cant_cast_as_class') unless Pf2emagic::Entries.casts_from?(char.magic, class_for_spell)

        [ match.first, hash[match.first] ]
      end

      # What SpellPick needs about the character whatever the spell, read inside the preview, so the preview can't
      # be out of force for one of these reads and in force for another.
      def self.spell_check_facts(char, type, class_for_spell)
        with_previewed_tradition(char, class_for_spell) do
          {
            'list' => type,
            'tradition' => Pf2emagic::Entries.tradition_of(char.magic, class_for_spell),
            'off_list_room' => Pf2emagic.off_list_room?(char, class_for_spell),
            'known' => known_for(char, type, class_for_spell)
          }
        end
      end

      # What the character already knows for this class, counting the picks this level has staged. A signature
      # spell is designated from the repertoire, so it asks the repertoire.
      def self.known_for(char, type, class_key)
        preview = type == 'spellbook' ? Pf2e.preview_spellbook(char, class_key) : Pf2e.preview_repertoire(char, class_key)

        preview[class_key] || {}
      end

      # ------------------------------------------------------------------------------
      # An innate spell
      # ------------------------------------------------------------------------------

      # An innate grant is recorded twice while the level is open: as the pending entry in the draft's
      # magic_stats, which is what advance/done hands to the magic object, and as a slot in the pool, which is
      # what the review screen counts. Neither is a spellcasting entry yet.
      def self.innate_plan(char, found, level, value, old_value, pool)
        list = found['list']
        return said_err(:no_new_spells, t('pf2emagic.innate_no_new_spells')) unless list.is_a?(Array)

        advancement = char.pf2_advancement || {}
        pending = innate_stats(advancement, found['class_key'])

        result = resolve_innate_spell(char, pending, level, value, old_value, list, pool)
        return said_err(:spell_refused, result) if result.is_a?(String)

        Ok.new(:state => { 'innate' => true, 'found' => found, 'level' => level, 'spell' => result[0], 'old_value' => old_value,
                           'advancement' => advancement, 'pending' => pending, 'list' => list })
      end

      def self.write_innate(char, plan)
        pending = plan['pending']
        old_value = plan['old_value']
        names = Array(pending['name'])
        replace_index = old_value ? names.index { |n| n.to_s.casecmp?(old_value) } : names.index { |n| n.to_s.downcase == 'open' }
        replaced = old_value && replace_index ? names[replace_index] : nil

        record_innate(char, plan['advancement'], pending, plan['spell'], plan['list'], plan['found'], plan['level'], old_value, replace_index)

        Ok.new(:state => { 'kind' => 'innate', 'spell' => plan['spell'], 'old' => replaced })
          .with_message('pf2e.add_ok', 'item' => plan['spell'], 'list' => 'innate spells')
      end

      # magic_stats is either a flat block of stats or one keyed by the source that granted them (a class, an
      # archetype, or a feat), so the pending innate entry is looked up both ways. The hash itself is answered,
      # so a choice can be recorded on it in place.
      def self.innate_stats(advancement, class_key)
        magic_stats = advancement['magic_stats']

        return nil if !magic_stats.is_a?(Hash)
        return magic_stats['innate_spell'] if magic_stats['innate_spell'].is_a?(Hash)

        source = if class_key
                   magic_stats.keys.find { |k| k.to_s.casecmp?(class_key.to_s) }
                 else
                   magic_stats.keys.find { |k| magic_stats[k].is_a?(Hash) && magic_stats[k]['innate_spell'].is_a?(Hash) }
                 end

        return nil if !source

        stats = magic_stats[source]

        stats.is_a?(Hash) ? stats['innate_spell'] : nil
      end

      # [ spell ], or the refusal as a rendered message.
      def self.resolve_innate_spell(char, pending, level, value, old_value, list, pool = nil)
        return t('pf2emagic.innate_no_new_spells') unless pending

        names = Array(pending['name'])

        if old_value
          return t('pf2emagic.innate_spell_to_delete_not_found') unless names.any? { |n| n.to_s.casecmp?(old_value) }
        else
          return t('pf2emagic.innate_no_new_spells') unless names.any? { |n| n.to_s.downcase == 'open' }
        end

        old = if list.index('open')
                'open'
              elsif old_value
                list.find { |s| s.to_s.downcase.include?(old_value.downcase) }
              end

        return t('pf2emagic.innate_spell_to_delete_not_found') unless old

        hash = pool || Pf2emagic.find_common_spells(char)
        match = hash.keys.select { |s| s.downcase == value.downcase }

        return t('pf2emagic.innate_no_such_spell') if match.empty?
        return t('pf2emagic.innate_multiple_matches', :item => 'spell') if match.size > 1

        to_add = match.first
        return t('pf2emagic.innate_spell_already_on_list_to_assign') if list.any? { |s| s.to_s.casecmp?(to_add) }

        failure = Pf2emagic::SpellPick.check_innate('rank' => level, 'details' => hash[to_add], 'tradition' => pending['tradition'],
                                                    'granted_rank' => pending['level'])

        return t(failure.key, **CharState.symbolize(failure.args)) if failure

        [ to_add ]
      end

      # `entries` is the rank-keyed hash this list lives in, so the rank's slots go back into the pool under the
      # same key the resolution found them under.
      def self.record_innate(char, advancement, pending, spell, list, found, level, old_value, replace_index)
        return unless replace_index

        names = Array(pending['name'])
        names[replace_index] = spell
        pending['name'] = names.size == 1 ? names.first : names

        open_slot = list.index('open')
        open_slot = list.index { |s| s.to_s.casecmp?(old_value) } if open_slot.nil? && old_value

        if open_slot
          list.delete_at open_slot
          list << spell
        end

        entries = found['entries']
        entries[level] = list

        to_assign = char.pf2_to_assign

        if found['class_key']
          to_assign['innate'] ||= {}
          to_assign['innate'][found['class_key']] = entries
        else
          to_assign['innate'] = entries
        end

        char.pf2_advancement = advancement
        char.pf2_to_assign = to_assign
        char.save
      end

      # ------------------------------------------------------------------------------
      # The swap
      # ------------------------------------------------------------------------------

      # Spells the character's specialty put in the repertoire, which are not theirs to trade away.
      def self.locked_spells(char)
        info = Global.read_config('pf2e_specialty', char.pf2_base_info['charclass'], char.pf2_base_info['specialize'])

        Advancement::Repertoire.granted(info, char.pf2_level)
      end

      def self.spell_named(term)
        matches = Pf2emagic.get_spells_by_name(term.to_s.strip)

        return Err.new(:no_such_spell, 'pf2emagic.no_such_spell') if matches.empty?
        return Err.new(:multiple_matches, 'pf2emagic.multiple_matches', 'item' => 'spell') if matches.size > 1

        matches.first
      end
    end
  end
end
