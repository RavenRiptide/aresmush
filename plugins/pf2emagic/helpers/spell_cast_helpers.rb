module AresMUSH
  module Pf2emagic

    def self.get_focus_casting_stat(stype)
      Global.read_config('pf2e_magic', 'focus_casting_stat', stype)
    end

    def self.cast_focus_spell(char, charclass, focus_type, spell, target_list)
      magic = char.magic

      caster_stats = get_caster_stats(char, charclass, focus_type)
      return caster_stats if caster_stats.is_a? String

      # Do they have this spell in their list for that type?
      splist = Entries.focus_spells(magic, focus_type)
      cantrip_list = Entries.focus_cantrips(magic, focus_type)

      spname = splist.select { |sp| sp.downcase.include?(spell.downcase) }
      cantrip_match = cantrip_list.select { |sp| sp.downcase.include?(spell.downcase) }

      if spname.empty? && !cantrip_match.empty?
        return t('pf2e.multiple_matches', :element => 'spell') if cantrip_match.size > 1
        return t('pf2emagic.focus_cantrip_wrong_cmd', :spell => cantrip_match.first)
      end

      return t('pf2emagic.no_match', :item => "spells") if spname.empty?
      return t('pf2e.multiple_matches', :element => 'spell') if spname.size > 1

      spname = spname.first
      spdeets = Global.read_config('pf2e_spells', spname)
      base = spdeets ? spdeets['base_level'].to_i : 0
      hlevel = get_auto_heighten_level(char)
      splevel = [ base, hlevel ].max.to_s

      # Do they have any focus points left in their pool?
      pool = focus_points_left(magic)

      return t('pf2emagic.not_enough_focus_points') unless pool > 0

      # Do the cast.
      magic.update(focus_pool: { 'current' => pool - 1 })

      caster_stats['focus type'] = focus_type
      caster_stats['spell level'] = splevel
      caster_stats['spell type'] = 'focus'
      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    def self.cast_focus_cantrip(char, charclass, focus_type, spell, target_list)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)
      magic = char.magic

      caster_stats = get_caster_stats(char, charclass, focus_type)
      return caster_stats if caster_stats.is_a? String

      splist = Entries.focus_cantrips(magic, focus_type)

      spname = splist.select { |sp| sp.downcase.include?(spell.downcase) }

      return t('pf2emagic.no_match', :item => "spells") if spname.empty?
      return t('pf2e.multiple_matches', :element => 'spell') if spname.size > 1

      spname = spname.first

      hlevel = get_auto_heighten_level(char).to_s
      splevel = "cantrip/#{hlevel}"

      caster_stats['focus type'] = focus_type
      caster_stats['spell level'] = splevel
      caster_stats['spell type'] = 'focus cantrip'
      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    def self.cast_signature_spell(char, charclass, spell, level=nil, target_list)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)
      magic = char.magic

      caster_stats = get_caster_stats(char, charclass)
      return caster_stats if caster_stats.is_a? String

      # Find_spell will be either an array if it found a unique match or a string if it didn't.
      find_spell = get_spell_details(spell)

      return find_spell if find_spell.is_a? String

      spname = find_spell[0]
      spdeets = find_spell[1]

      base = spdeets['base_level'].to_i

      cc_spells = magic.spells_today
      cc_spells_2day = cc_spells[charclass]
      return t('pf2emagic.no_available_slots') unless cc_spells_2day

      auto_heighten = level.nil? && base > 0

      if auto_heighten
        castable_slot_levels = cc_spells_2day.keys
                                          .map { |lv| lv.to_s.downcase == 'cantrip' ? 0 : lv.to_i }
                                          .reject(&:zero?)

        return t('pf2emagic.no_available_slots') if castable_slot_levels.empty?

        highest_level = castable_slot_levels.max
        highest_key = if cc_spells_2day.key?(highest_level.to_s)
                        highest_level.to_s
                      elsif cc_spells_2day.key?(highest_level)
                        highest_level
                      end

        highest_slots = highest_key ? cc_spells_2day[highest_key].to_i : 0
        if highest_slots <= 0 && !(highest_key && CastFeats.overflow_feat(char, charclass, highest_level, highest_level))
          abs_level = highest_level.to_i.abs
          suffix =  case abs_level % 10
                    when 1 then 'st'
                    when 2 then 'nd'
                    when 3 then 'rd'
                    else 'th'
                   end
          level_label = "#{highest_level}#{suffix}-rank"

          return t('pf2emagic.signature_autoheighten_no_slots', :level => level_label)
        end

        splevel = highest_level.to_s
      else
        splevel = level ? level.to_i : base

        # If specified, level must be at least the base level of the spell. Level is an integer here.
        return t('pf2emagic.invalid_level') if splevel < base

        splevel = splevel.zero? ? 'cantrip' : splevel.to_s
      end

      # Signature means that you can cast that spell at the level you know it at, at its base level, or any
      # level in between.
      castable_levels = cc_spells_2day.keys
                                 .map { |lv| lv.to_s.downcase == 'cantrip' ? 0 : lv.to_i }
      max_castable_level = castable_levels.max || 0

      known_signature_levels = Pf2emagic::Entries.signature_ranks(magic, charclass, spname)
      is_signature_spell = !known_signature_levels.empty?

      available = if splevel == 'cantrip'
                    is_signature_spell && base.zero?
                  else
                    slot_key = if cc_spells_2day.key?(splevel)
                                 splevel
                               elsif cc_spells_2day.key?(splevel.to_i)
                                 splevel.to_i
                               end
                    slots = slot_key ? cc_spells_2day[slot_key] : nil
                    !slots.nil? && is_signature_spell && splevel.to_i.between?(base, max_castable_level) &&
                      (slots > 0 || !CastFeats.overflow_feat(char, charclass, splevel, max_castable_level).nil?)
                  end

      unless available
        focus_msg = focus_casting_mismatch_msg(char, charclass, spell)
        return focus_msg if focus_msg

        return t('pf2emagic.invalid_signature_level')
      end

      # Do the cast and return a caster hash.

      if splevel == 'cantrip'
        hlevel = get_auto_heighten_level(char).to_s
        splevel = "cantrip/#{hlevel}"
      else
        slot_key = if cc_spells_2day.key?(splevel)
                     splevel
                   elsif cc_spells_2day.key?(splevel.to_i)
                     splevel.to_i
                   end
        slots = slot_key ? cc_spells_2day[slot_key] : nil
        return t('pf2emagic.no_available_slots') if slots.nil?

        overflow_feat = CastFeats.overflow_feat(char, charclass, splevel, max_castable_level) unless slots > 0
      end

      caster_stats['spell level'] = splevel
      caster_stats['spell type'] = 'signature'

      if overflow_feat
        CastFeats.spend_overflow(magic, overflow_feat, splevel)
        caster_stats['spell type'] = overflow_feat
      elsif !splevel.to_s.start_with?('cantrip')
        cc_spells_2day[slot_key] = slots - 1
        cc_spells[charclass] = cc_spells_2day
        magic.update(spells_today: cc_spells)
      end

      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    def self.cast_prepared_spell(char, charclass, spell, level=nil, target_list)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)
      magic = char.magic

      caster_stats = get_caster_stats(char, charclass)
      return caster_stats if caster_stats.is_a? String

      # Find_spell will be either an array if it found a unique match or a string if it didn't.
      find_spell = get_spell_details(spell)

      return find_spell if find_spell.is_a? String

      spname = find_spell[0]
      spdeets = find_spell[1]

      # Is that spell available at that level today? Named without a rank, it is cast from the lowest
      # rank it is prepared at today, or its own.
      cc_spells = magic.spells_today
      cc_spells_2day = cc_spells[charclass]
      prepared_at = (cc_spells_2day || {}).select { |rank, list| rank != 'cantrip' && Array(list).include?(spname) }
                                          .keys.min_by(&:to_i)

      splevel = (level || prepared_at || spdeets['base_level']).to_s

      # Not prepared on its own, but in a slot holding two spells (Split Slot, Spell Combination), or
      # cast by giving up a divine font spell (Restorative Channel).
      unless Array((cc_spells_2day || {})[splevel]).include?(spname)
        pair = SlotFeats.cast_from_pair(magic, charclass, spname, level)

        return cast_from_slot_pair(caster_stats, pair, spname, target_list) if pair

        held_open = SlotFeats.cast_from_open(char, magic, charclass, spname, level) unless prepared_at
        return cast_from_slot_pair(caster_stats, held_open, spname, target_list) if held_open

        trade =CastFeats.font_trade(char, charclass, spname, level) unless prepared_at
        if trade
          CastFeats.spend_font_trade(magic, charclass, trade)

          caster_stats['spell level'] = trade['rank']
          caster_stats['spell type'] = "#{trade['feat']} (#{trade['from']})"
          caster_stats['targets'] = target_list unless target_list.empty?
          caster_stats['spell name'] = spname

          return caster_stats
        end
      end

      return t('pf2emagic.no_available_slots') unless cc_spells_2day

      splist = cc_spells_2day[splevel]
      return t('pf2emagic.no_available_slots') unless splist

      available = splist.include? spname
      unless available
        focus_msg = focus_casting_mismatch_msg(char, charclass, spell)
        return focus_msg if focus_msg

        return t('pf2emagic.not_prepared_at_level')
      end

      # Unless it's a cantrip, deduct the spell from today's prepared list and return a caster hash.

      if splevel == 'cantrip'
        # Oh, and, if it is a cantrip, don't forget to auto-heighten.
        hlevel = get_auto_heighten_level(char).to_s
        splevel = splevel + "/#{hlevel}"
      else
        splist = splist - [ spname ]
        cc_spells_2day[splevel] = splist
        cc_spells[charclass] = cc_spells_2day
        magic.update(spells_today: cc_spells)
      end

      caster_stats['spell level'] = splevel
      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    # The combination (Spell Combination) that casting this prepared spell would spend, left in the day, or
    # nil: where the spell is not prepared on its own at the rank asked for, or at any rank when none was,
    # and a combination slot holds it. Asked before the slot is spent, so a cast it would refuse costs nothing.
    def self.combination_for(char, charclass, spell, level = nil)
      magic = char.magic
      found = get_spell_details(spell)
      return nil unless magic && found.is_a?(Array)

      today = (magic.spells_today || {})[charclass] || {}
      alone = if level
                Array(today[level.to_s]).include?(found[0])
              else
                today.any? { |rank, list| rank != 'cantrip' && Array(list).include?(found[0]) }
              end
      return nil if alone

      pair = SlotFeats.pair_holding(magic, charclass, found[0], level)
      pair && SlotFeats.combined?(pair) ? pair : nil
    end

    # A spell cast from a slot a feat changed: the one named (Split Slot, Form Retention), or both at once
    # as a combined spell (Spell Combination), at the rank the slot was prepared to cast at.
    def self.cast_from_slot_pair(caster_stats, pair, spname, target_list)
      both = pair['cast'].to_s == 'both'

      caster_stats['spell name'] = both ? Array(pair['spells']).join(' + ') : spname
      # The component spells, which an encounter resolves as one spell (`Acting.cast_combined`).
      caster_stats['combined'] = Array(pair['spells']) if both
      caster_stats['spell level'] = pair['cast_rank'].to_s
      caster_stats['spell type'] = "#{pair['feat']} (#{Pf2emagic.ordinal_level(pair['rank'])}-rank slot)"
      caster_stats['targets'] = target_list unless target_list.empty?
      # A retained spell (Form Retention) lasts longer than its own duration.
      caster_stats['lasts'] = pair['lasts'] if pair['lasts'].is_a?(Hash)

      caster_stats
    end

    def self.cast_spont_spell(char, charclass, spell, level=nil, target_list)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)
      magic = char.magic

      caster_stats = get_caster_stats(char, charclass)
      return caster_stats if caster_stats.is_a? String

      # Find_spell will be either an array if it found a unique match or a string if it didn't.
      find_spell = get_spell_details(spell)

      return find_spell if find_spell.is_a? String

      spname = find_spell[0]
      spdeets = find_spell[1]

      base = spdeets['base_level'].to_i

      splevel = level ? level.to_i : base

      # If specified, level must be at least the base level of the spell. Level is an integer here.
      return t('pf2emagic.invalid_level') if splevel < base
      
      splevel = splevel.zero? ? 'cantrip' : splevel.to_s

      # Spontaneous casters can cast a spell at a given level only if either:
      # 1) They know that spell at that specific level in their repertoire, or
      # 2) It is one of their signature spells and the requested level is valid.
      cc_spells = magic.spells_today
      cc_spells_2day = cc_spells[charclass]
      return t('pf2emagic.no_available_slots') unless cc_spells_2day

      castable_levels = cc_spells_2day.keys
                 .map { |lv| lv.to_s.downcase == 'cantrip' ? 0 : lv.to_i }
      max_castable_level = castable_levels.max || 0

      # Through Entries, so a source recorded as an entry rather than in the class-keyed hash -
      # a spontaneous archetype, an item - can be cast from.
      repertoire = Pf2emagic::Entries.known(magic, charclass)
      known_at_level = Array(repertoire[splevel]).include?(spname) ||
                       Array(repertoire[splevel.to_i]).include?(spname)

      known_signature_levels = Pf2emagic::Entries.signature_ranks(magic, charclass, spname)
      is_signature_spell = !known_signature_levels.empty?

      valid_signature_level = if splevel == 'cantrip'
                                is_signature_spell && base.zero?
                              else
                                is_signature_spell && splevel.to_i.between?(base, max_castable_level)
                              end

      can_cast_at_level = known_at_level || valid_signature_level

      # A feat's slot for certain spells (Divine Evolution) is at the highest rank, and it casts a
      # spell outside the repertoire too. It is spent first when the cast is at that rank, since it
      # can be spent on nothing else; with no rank asked for, only when nothing else could cast it.
      bonus_feat = BonusSlots.usable(char, charclass, spname).first if splevel != 'cantrip'

      if bonus_feat && base <= max_castable_level && (level ? splevel.to_i == max_castable_level : !can_cast_at_level)
        BonusSlots.spend(magic, bonus_feat)

        caster_stats['spell level'] = max_castable_level.to_s
        caster_stats['targets'] = target_list unless target_list.empty?
        caster_stats['spell name'] = spname
        caster_stats['spell type'] = "#{bonus_feat} slot"

        return caster_stats
      end

      # A battle form cast from a slot as if it were a signature spell (Greater Physical Evolution).
      form_feat = if !can_cast_at_level && splevel != 'cantrip' && splevel.to_i.between?(base, max_castable_level)
                    CastFeats.battle_form_feat(char, charclass, spname)
                  end
      can_cast_at_level ||= !form_feat.nil?

      unless can_cast_at_level
        focus_msg = focus_casting_mismatch_msg(char, charclass, spell)
        return focus_msg if focus_msg

        return t('pf2emagic.not_in_list')
      end

      # Slots are not neccessary for cantrips. A rank whose slots have run out may still be cast at by
      # a feat (Studious Capacity).
      overflow_feat = nil

      if splevel != 'cantrip'
        slot_key = if cc_spells_2day.key?(splevel)
                     splevel
                   elsif cc_spells_2day.key?(splevel.to_i)
                     splevel.to_i
                   end
        slots = slot_key ? cc_spells_2day[slot_key] : nil
        return t('pf2emagic.no_available_slots') unless slots

        overflow_feat = CastFeats.overflow_feat(char, charclass, splevel, max_castable_level) unless slots > 0
        return t('pf2emagic.no_available_slots') unless slots > 0 || overflow_feat
      end

      # Do the cast and return a caster hash. Cantrip recalculates level for auto-heightening.

      if splevel == 'cantrip'
        hlevel = get_auto_heighten_level(char).to_s
        splevel = splevel + "/#{hlevel}"
      elsif overflow_feat
        CastFeats.spend_overflow(magic, overflow_feat, splevel)
        caster_stats['spell type'] = overflow_feat
      else
        slots = slots - 1
        cc_spells_2day[slot_key] = slots
        cc_spells[charclass] = cc_spells_2day
        magic.update(spells_today: cc_spells)
      end

      if form_feat
        CastFeats.spend_battle_form(magic, form_feat)
        caster_stats['spell type'] = form_feat
      end

      caster_stats['spell level'] = splevel
      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    # The tradition an innate spell is cast as, where its caster may decide each time: a Mountainkeeper egalrin
    # casts a spell from their heritage or an egalrin ancestry feat as divine or primal. A heritage says so with
    # `casts_as: { traditions: [ divine, primal ], trait: egalrin }`, the trait being the one its ancestry's feats
    # have. `words` is what the caster said; answers nil where they said neither or have no such choice.
    def self.innate_cast_as(char, spell, words)
      heritage = Global.read_config('pf2e_heritage', (char.pf2_base_info || {})['heritage'].to_s)
      choice = heritage.is_a?(Hash) ? heritage['casts_as'] : nil
      said = choice && Array(words).map { |word| word.to_s.downcase }.find { |word| Array(choice['traditions']).include?(word) }

      return nil unless said

      feats = Pf2e.feats_in_play(char).uniq.filter_map { |name| Global.read_config('pf2e_feats', name) }
                  .select { |info| info.is_a?(Hash) && Array(info['traits']).include?(choice['trait']) }

      innate_names([ heritage ] + feats).any? { |name| name.casecmp?(spell.to_s) } ? said : nil
    end

    # Every innate spell named anywhere in this config, whichever way a feat gives it.
    def self.innate_names(info)
      case info
      when Hash
        info.flat_map { |key, value| key == 'innate_spell' && value.is_a?(Hash) ? Array(value['name']).map(&:to_s) : innate_names(value) }
      when Array
        info.flat_map { |one| innate_names(one) }
      else
        []
      end
    end

    def self.cast_innate_spell(char, spell, target_list)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)
      magic = char.magic

      # Find_spell will be either an array if it found a unique match or a string if it didn't.
      find_spell = get_spell_details(spell)

      return find_spell if find_spell.is_a? String

      spname = find_spell[0]

      # Is that spell name in their list of innate spells?

      return t('pf2emagic.not_in_innate_list', :name => spname) unless Entries.knows_innate?(magic, spname)

      # Innate spells are structured a little differently and may overwrite base caster stats. One
      # spell can be granted more than once at different ranks, so which grant to cast from is a
      # decision, and it is Entries' to make.
      spinfo = Entries.innate_to_cast(magic, spname, (magic.spells_today || {})['innate'])

      level = spinfo['level'].to_s
      if level.downcase != 'cantrip' && level.to_i > 0
        cc_spells = magic.spells_today || {}
        innate_today = cc_spells['innate'] || {}
        level_uses = innate_today[level] || []

        use_index = level_uses.index(spname)
        return t('pf2emagic.no_available_slots') unless use_index

        level_uses.delete_at(use_index)
        innate_today[level] = level_uses
        cc_spells['innate'] = innate_today

        magic.update(spells_today: cc_spells)
      end

      # Everything about an innate cast is its grant's, but the proficiency, which is the character's
      # innate one.
      caster_stats = { 'prof_level' => Array((magic.tradition || {})['innate'])[1] || 'trained' }
      caster_stats['tradition'] = spinfo['tradition']
      caster_stats['spell level'] = Entries.innate_rank(magic, spinfo)
      caster_stats['spell type'] = 'innate'
      caster_stats['spell_abil'] = spinfo['cast_stat']
      caster_stats['modifier'] = Pf2eAbilities.abilmod(Pf2eAbilities.get_score(char,spinfo['cast_stat']))
      caster_stats['targets'] = target_list unless target_list.empty?
      caster_stats['spell name'] = spname

      caster_stats
    end

    def self.cast_spell(char, charclass, spell, target_list, level=nil, switch=nil)
      return t('pf2emagic.not_caster') unless Pf2emagic.is_caster?(char)

      # Spell type is either specified in the switch or determined by character class.
      # Note: This function assumes and expects that charclass is passed as titlecase.
      spell_type = if switch
                     switch
                   elsif charclass.to_s.downcase == 'innate'
                     'innate'
                   else
                     Pf2emagic.get_caster_type(charclass)
                   end

      return t('pf2emagic.not_casting_class', :cc => charclass) unless spell_type

      # Spell_type can be 'focus', 'focusc', 'signature', 'prepared', 'spontaneous', or 'innate'. Anything
      # else should throw back an error.

      case spell_type
      when 'focusc'
        focus_type = Global.read_config('pf2e_magic', 'focus_type_by_source', charclass)

        msg = cast_focus_cantrip(char, charclass, focus_type, spell, target_list)
      when 'focus'
        # Focus spells need a special check for Oracle's curse lock.
        revelation_lock = charclass == 'Oracle' ? char.magic.revelation_locked : false

        return t('pf2emagic.revelation_locked') if revelation_lock

        focus_type = Global.read_config('pf2e_magic', 'focus_type_by_source', charclass)
        msg = cast_focus_spell(char, charclass, focus_type, spell, target_list)
      when 'innate'
        msg = cast_innate_spell(char, spell, target_list)
      when 'signature'
        msg = cast_signature_spell(char, charclass, spell, level, target_list)
      when 'prepared'
        msg = cast_prepared_spell(char, charclass, spell, level, target_list)
      when 'spontaneous'
        msg = cast_spont_spell(char, charclass, spell, level, target_list)
      else
        return t('pf2e.bad_switch', :cmd => 'cast')
      end

      msg
    end

    def self.focus_casting_mismatch_msg(char, charclass, spell)
      magic = char.magic
      focus_type = Global.read_config('pf2e_magic', 'focus_type_by_source', charclass)
      return nil unless focus_type

      focus_spells = Entries.focus_spells(magic, focus_type)
      focus_cantrips = Entries.focus_cantrips(magic, focus_type)

      # A name that is a spell in its own right is that spell: `heal` is Heal, whatever Heal Animal is.
      named = get_spells_by_name(spell)
      return nil if named.size == 1 && named.first.casecmp?(spell.strip) && !(focus_spells + focus_cantrips).include?(named.first)

      spell_match = focus_spells.select { |sp| sp.downcase.include?(spell.downcase) }
      cantrip_match = focus_cantrips.select { |sp| sp.downcase.include?(spell.downcase) }

      return nil if spell_match.empty? && cantrip_match.empty?

      if (spell_match.size + cantrip_match.size) > 1
        return t('pf2e.multiple_matches', :element => 'spell')
      end

      return t('pf2emagic.focus_cantrip_cast_cmd', :spell => cantrip_match.first) unless cantrip_match.empty?

      t('pf2emagic.focus_spell_cast_cmd', :spell => spell_match.first)
    end

    def self.get_caster_stats(char, charclass, is_focus=false)
      magic = char.magic

      # Can this character cast as this class?

      return t('pf2emagic.not_casting_class', :cc => charclass) unless Entries.casts_from?(magic, charclass)

      spell_abil = PF2Magic.get_spell_abil(char, charclass, is_focus)
      tradition = Entries.tradition_of(magic, charclass)
      prof_level = Entries.proficiency_of(magic, charclass)
      modifier = Pf2eAbilities.abilmod(Pf2eAbilities.get_score(char, spell_abil))

      # Return a hash of all the pieces of their casting stats for that class.

      {
        'tradition' => tradition,
        'prof_level' => prof_level,
        'spell_abil' => spell_abil,
        'modifier' => modifier
      }

    end

    def self.get_auto_heighten_level(char)
      # Some spells, such as cantrips, autoheighten to half the character's level, rounded up.
      (char.pf2_level / 2.0).ceil.clamp(1, 10)
    end

  end
end
