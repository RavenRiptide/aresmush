module AresMUSH
  module Pf2e
    module Advancement

      # Spending the raise slots a level hands out: ability boosts, a skill increase, or a
      # skill increase restricted to a named list.
      #
      # Each type is a row in TYPES saying which to_assign key it spends and which function
      # spends it. Everything lands in the advancement draft; nothing touches the sheet until
      # the level is committed.
      module Raises

        BOOSTS_PER_LEVEL = 4

        # A skill slot can be marked open in four ways, and which of them a given pick may
        # spend depends on whether the skill is a Lore and whether the character is untrained
        # in it. Listed most specific first: the first token this pick is allowed to spend is
        # the one it takes.
        SLOT_PREFERENCE = {
          # [ lore?, untrained? ] => the tokens it may spend, in order
          [ true, true ] => [ 'open lore untrained', 'open lore', 'open untrained', 'open' ],
          [ true, false ] => [ 'open lore', 'open' ],
          [ false, true ] => [ 'open untrained', 'open' ],
          [ false, false ] => [ 'open' ]
        }.freeze

        # Which skill increase a pick is for, when the pick says: any of them, or one only for an untrained skill.
        # A pick that doesn't say takes the most specific one it can, by SLOT_PREFERENCE.
        SKILL_SLOTS = {
          'free' => lambda { |token| !Pf2e.untrained_only_token?(token) },
          'untrained' => lambda { |token| Pf2e.untrained_only_token?(token) }
        }.freeze

        def self.set(state, args)
          type = args['type'].to_s.downcase
          spec = TYPES[type]

          return Err.new(:bad_option, 'pf2e.adv_not_an_option') unless spec

          key = spec['slot']

          return Err.new(:bad_option, 'pf2e.adv_not_an_option') if state['to_assign'][key].nil?

          spec['spend'].call(state, key, args['value'].to_s, args['slot'])
        end

        # ------------------------------------------------------------------------------
        # Ability boosts: four at once, all different, none already taken this level
        # ------------------------------------------------------------------------------

        def self.boost(state, key, value, _slot = nil)
          wanted = value.split(/[\s,]+/).reject(&:empty?)

          return Err.new(:boost_count, 'pf2e.adv_ability_boost_count') unless wanted.size == BOOSTS_PER_LEVEL
          return Err.new(:boost_unique, 'pf2e.adv_ability_boost_unique') unless wanted.uniq { |a| a.to_s.upcase }.size == wanted.size

          names = wanted.map { |w| Array(state['abilities']).find { |a| a.to_s.casecmp?(w) } }

          return Err.new(:bad_option, 'pf2e.bad_option', 'element' => 'attribute', 'options' => Array(state['abilities']).join(", ")) unless names.all?

          slots = Array(state['to_assign'][key])

          return Err.new(:no_free, 'pf2e.no_free', 'element' => 'attribute boosts') if slots.count('open') < BOOSTS_PER_LEVEL

          taken = slots.reject { |s| s == 'open' }

          return Err.new(:boost_unique, 'pf2e.adv_ability_boost_unique') if taken.any? { |t| names.any? { |n| n.to_s.casecmp?(t.to_s) } }

          filled = (taken + names).sort

          to_assign = state['to_assign'].merge(key => filled)
          advancement = state['advancement'].merge(key => filled)

          outcome = Ok.new(:state => state.merge('to_assign' => to_assign, 'advancement' => advancement))
            .with_message('pf2e.adv_raise_selected', 'name' => names.join(", "))

          intelligence_bonus(outcome, names)
        end

        # Raising Intelligence far enough to move the modifier hands out a skill and a
        # language, which are themselves slots to spend.
        def self.intelligence_bonus(outcome, names)
          state = outcome.state

          return outcome unless names.any? { |n| n.to_s.casecmp?('Intelligence') }

          score = (state['ability_scores'] || {})['Intelligence'].to_i
          raised = Pf2eAbilities.boosted_score(score, 1)

          return outcome unless Pf2eAbilities.abilmod(raised) > Pf2eAbilities.abilmod(score)

          to_assign = state['to_assign'].dup
          advancement = state['advancement'].dup

          # Shared with the legacy path on purpose: the token vocabulary belongs in one place.
          Pf2e.add_open_skill_slot(to_assign, advancement, false, true)
          to_assign['open languages'] = Array(to_assign['open languages']) + [ 'open' ]

          Ok.new(
            :state => state.merge('to_assign' => to_assign, 'advancement' => advancement),
            :grants => outcome.grants,
            :messages => outcome.messages + [ { 'key' => 'pf2e.adv_int_mod_bonus', 'args' => {}, 'type' => 'ooc' } ],
            :revocations => outcome.revocations
          )
        end

        # ------------------------------------------------------------------------------
        # Skill increases
        # ------------------------------------------------------------------------------

        # An open increase never goes to a skill marked hidden - those come only from the feat or
        # feature that grants them (Bardic Lore, for one) - so one is refused as if it weren't there.
        def self.increase(state, key, value, slot = nil)
          skills = state['config'].read('pf2e_skills') || {}
          skill = skills.keys.find { |s| s.to_s.casecmp?(value) && !(skills[s].is_a?(Hash) && skills[s]['hidden']) }

          return Err.new(:bad_skill, 'pf2e.bad_skill', 'name' => value) unless skill

          spend_skill_slot(state, key, skill, slot)
        end

        # A slot that came with its own list of allowed skills.
        def self.increase_choice(state, key, value, _slot = nil)
          allowed = Array(state['to_assign'][key])
          skill = allowed.find { |s| s.to_s.casecmp?(value) }

          return Err.new(:bad_skill_choice, 'pf2e.bad_skill_choice', 'options' => allowed.join(", ")) unless skill

          # One pick, so an earlier one is being replaced rather than added to.
          level_failure = refusal(state, skill, key)
          return level_failure if level_failure

          staged(state, key, skill)
        end

        def self.spend_skill_slot(state, key, skill, slot = nil)
          slots = Array(state['to_assign'][key])
          open = slots.select { |s| Pf2e.open_skill_token?(s) }

          # Nothing open means the slot holds an earlier pick rather than markers, and picking
          # again replaces it - which is how the command has always behaved.
          replacing = open.empty? ? key : nil

          level_failure = refusal(state, skill, replacing)
          return level_failure if level_failure

          return staged(state, key, skill) if replacing

          untrained = level_prof(state, skill).to_s.casecmp?('untrained')

          # Which markers this skill is allowed to spend, most specific first. Slots.fill takes
          # the first of them that is actually open.
          allowed = SLOT_PREFERENCE[[ Pf2e.lore_skill?(skill), untrained ]]
          allowed = allowed.select(&SKILL_SLOTS[slot]) if SKILL_SLOTS.key?(slot)
          filled = Slots.apply(state['to_assign'], [ Slots.fill(key, skill, :tokens => allowed) ])

          if filled.is_a?(Err)
            # Say *why* it cannot be spent: a slot reserved for untrained skills reads differently
            # from one reserved for lores.
            blocked = open.any? { |s| Pf2e.untrained_only_token?(s) } && !untrained

            return Err.new(:untrained_only, 'pf2e.adv_untrained_only') if blocked

            return Err.new(:lore_required, 'pf2e.adv_lore_required')
          end

          Ok.new(:state => state.merge(
              'to_assign' => filled,
              'advancement' => state['advancement'].merge(key => filled[key])
            ))
            .with_message('pf2e.adv_raise_selected', 'name' => skill)
        end

        # A re-pick, replacing what was chosen before.
        def self.staged(state, key, value)
          Ok.new(:state => state.merge(
              'to_assign' => state['to_assign'].merge(key => value),
              'advancement' => state['advancement'].merge(key => value)
            ))
            .with_message('pf2e.adv_raise_selected', 'name' => value)
        end

        # ------------------------------------------------------------------------------
        # What an open increase can be spent on
        # ------------------------------------------------------------------------------

        # Each skill an open increase of the type takes at this level, sorted by name, with the rank it goes from
        # and the rank it goes to, and whether it's a lore. Asked of `set` itself, so a list never offers a skill the pick would refuse.
        # A skill already at the highest rank is left out, since an increase would give it nothing. Empty once
        # the increase is made. `slot` asks about one of SKILL_SLOTS alone.
        def self.candidates(state, type, slot = nil)
          key = TYPES[type]['slot']
          slots = state['to_assign'][key]
          restricted = type == 'skill choice'
          return [] unless slots.is_a?(Array) && (restricted || slots.any? { |slot| Pf2e.open_skill_token?(slot) })

          skills = state['config'].read('pf2e_skills') || {}
          names = restricted ? slots : skills.keys.reject { |name| skills[name].is_a?(Hash) && skills[name]['hidden'] }

          names.sort.filter_map do |name|
            to = next_prof(state, name)
            next unless to && set(state, 'type' => type, 'value' => name, 'slot' => slot).ok?

            { 'name' => name, 'from' => level_prof(state, name), 'to' => to, 'lore' => Pf2e.lore_skill?(name, skills[name]) }
          end
        end

        # ------------------------------------------------------------------------------
        # Proficiency questions, answered from the sheet rather than from Redis
        # ------------------------------------------------------------------------------

        def self.current_prof(state, skill)
          sheet = state['sheet']
          held = (sheet['skills'] || {}).merge(sheet['lores'] || {})

          key = held.keys.find { |k| k.to_s.casecmp?(skill.to_s) }

          key ? held[key] : 'untrained'
        end

        # Where an increase lands is measured from the rank this level already leaves the skill at, so
        # the regular increase and a restricted one - an archetype's, Stylish Tricks' - cannot both
        # spend themselves on one skill and carry it past what the level allows.
        STAGED_RAISE_KEYS = [ 'raise skill', 'raise skill choice' ].freeze

        # Raises this level holds for one skill: picks made, and a feat's `raise_skill` grant waiting
        # for advance/done. `replacing` names a key whose pick is being replaced, so it does not count.
        def self.staged_raises(state, skill, replacing = nil)
          advancement = state['advancement'] || {}

          staged = STAGED_RAISE_KEYS.reject { |k| k == replacing }.flat_map { |k| Array(advancement[k]) }

          (advancement['grants'] || {}).each_value do |payload|
            staged += Array(payload['raise_skill']) if payload.is_a?(Hash)
          end

          staged.reject { |s| s.to_s.strip.empty? || Pf2e.open_skill_token?(s) }
                .count { |s| s.to_s.casecmp?(skill.to_s) }
        end

        def self.level_prof(state, skill, replacing = nil)
          progression = Array(state['config'].read('pf2e', 'prof_progression'))
          held = current_prof(state, skill).to_s
          index = progression.index(held)

          return held unless index

          progression[[ index + staged_raises(state, skill, replacing), progression.size - 1 ].min]
        end

        def self.next_prof(state, skill, replacing = nil)
          progression = Array(state['config'].read('pf2e', 'prof_progression'))
          index = progression.index(level_prof(state, skill, replacing).to_s)

          index ? progression[index + 1] : nil
        end

        # The level a proficiency may first be reached at, per pf2e.min_level_for_prof.
        def self.min_level(state, prof)
          progression = Array(state['config'].read('pf2e', 'prof_progression'))
          index = progression.index(prof)

          return nil unless index

          Array(state['config'].read('pf2e', 'min_level_for_prof'))[index]
        end

        # Why an increase can't be spent on the skill: it's already legendary, counting this level's other picks, or
        # the rank it would reach needs a higher level. Nil when it can.
        def self.refusal(state, skill, replacing = nil)
          return Err.new(:already_legendary, 'pf2e.adv_already_legendary', 'skill' => skill) unless next_prof(state, skill, replacing)

          too_low?(state, skill, replacing)
        end

        # The raise applies at the level being gained, which is one past where they are now.
        def self.too_low?(state, skill, replacing = nil)
          required = min_level(state, next_prof(state, skill, replacing)).to_i

          return nil if state['level'].to_i + 1 >= required

          Err.new(:not_minimum_level, 'pf2e.not_minimum_level', 'level' => required)
        end

        # Keyed by the word the player types after `advance/raise`. `slot` is the to_assign key it
        # spends, which keeps its stored name: attribute boosts were once typed as `ability`, and
        # drafts in progress and the class table's `raise:` lists still call the slot that.
        TYPES = {
          'attributes' => { 'slot' => 'raise ability', 'spend' => lambda { |state, key, value, slot| Raises.boost(state, key, value, slot) } },
          'skill' => { 'slot' => 'raise skill', 'spend' => lambda { |state, key, value, slot| Raises.increase(state, key, value, slot) } },
          'skill choice' => { 'slot' => 'raise skill choice', 'spend' => lambda { |state, key, value, slot| Raises.increase_choice(state, key, value, slot) } }
        }.freeze
      end
    end
  end
end
