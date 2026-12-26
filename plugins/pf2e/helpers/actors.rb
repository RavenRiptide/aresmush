module AresMUSH
  module Pf2e

    # Whoever the engine is working on: a character, or a creature in an encounter.
    #
    # The two answer the same questions differently. A character's figures are built from their sheet;
    # a creature's are its stat block's numbers. A character carries gear, has feats, writes derived
    # values and hears about their own turn; a creature has abilities, is run by the GM and has only its
    # hit points. Foundry has the same split - one actor, with a character and an NPC beneath it.
    #
    # So each is an object answering the engine's questions, and the one place that asks which kind of
    # thing it has is `Actors.of`. Code that works on "whoever" asks the actor; it never asks whether
    # the actor is a creature.
    module Actors

      def self.of(holder)
        return CompanionActor.new(holder) if holder.is_a?(Pf2eNpc) && holder.companion?
        return FamiliarActor.new(holder) if holder.is_a?(Pf2eNpc) && holder.familiar?
        return CreatureActor.new(holder) if holder.is_a?(Pf2eNpc)
        return EncounterCharacterActor.new(holder) if holder.is_a?(Pf2eCombatantState)

        CharacterActor.new(holder)
      end
    end

    # What both kinds of actor share.
    class Actor
      attr_reader :holder

      def initialize(holder)
        @holder = holder
      end

      def name
        @holder.name
      end

      # What a Strike rolled with `critical` does, after what the target resists - as rows of damage.
      def strike_damage(_attack, _check, _critical)
        []
      end

      # An ability or a Strike's follow-up that no action catalogue holds, by the name typed.
      # The conditions that are part of what they are, each with where it comes from.
      def permanent_conditions
        []
      end

      def reactions?
        true
      end

      # The actions a turn of theirs holds before anything takes from it.
      def turn_actions
        TurnState.regained(@holder)
      end

      # It has just gone down: what that brings beyond going down, into the report.
      def fallen(_out)
      end

      def own_ability(_term)
        nil
      end

      def own_abilities
        []
      end

      def follow_up(_term)
        nil
      end

      def critical_specialization(_attack)
        nil
      end

      def listed_spell_rank(_spell)
        nil
      end

      # The encounter a character stands in as this holder, or nil for a character on their own sheet.
      def encounter
        nil
      end

      # Which kind of creature acting on a master's turn it is: 'familiar', 'companion', or nil for anyone
      # with a turn of their own.
      def minion_kind
        nil
      end

      # Whether they die as a character does: dying at 0 Hit Points, recovery checks, and Death Consent
      # deciding whether they may die. Characters, and animal companions ("Knocked Out and Dying", Player
      # Core); a creature is dead at 0 Hit Points.
      def dies_as_character?
        false
      end

      # The record `Pf2eHP` keeps their damage on where it isn't a character's hit points record: an animal
      # companion's own creature record.
      def hit_point_record
        nil
      end

      # What else is said when they die: for an animal companion, that staff record it on its master's sheet.
      def death_note
        nil
      end
    end

    # Hit points as a character's go: damage that leaves them dying, healing that brings them back, and
    # death as `Pf2eHP` has it. A character's, and an animal companion's.
    module DiesAsCharacter
      def dies_as_character?
        true
      end

      # What they took after what they resist, and under `fate` what became of them if it settled that:
      # `:dead`, or `:spared` where it would have killed and may not.
      def damage(amount, kind = nil, is_dm: nil, critical: false, continuing: false, about: [], once: nil)
        held = IWR.apply(IWR.of(@holder), amount.to_i, kind, about, :once => once)
        had = Pf2eHP.get_current_hp(@holder).positive?
        fate = Pf2eHP.modify_damage(@holder, held['amount'], false, is_dm, kind, [], :critical => critical,
                                                                                   :continuing => continuing, :resisted => true,
                                                                                   :nonlethal => IWR.facts(nil, about).include?(CharacterActor::NONLETHAL))

        # `fell` is that this is what took their last hit points.
        held.merge('fate' => fate, 'fell' => had && !Pf2eHP.get_current_hp(@holder).positive?)
      end

      # Dead at a stroke, whatever their hit points: a vorpal weapon's decapitation.
      def slay!
        Pf2eHP.kill(@holder)
      end

      # What they regained, which is no more than they had lost.
      def heal(amount, options = [])
        before = Pf2eHP.get_hp_obj(@holder).damage.to_i

        Pf2eHP.modify_damage(@holder, amount.to_i, true, false, nil, options)

        before - Pf2eHP.get_hp_obj(@holder).damage.to_i
      end
    end

    class CharacterActor < Actor
      include DiesAsCharacter

      def creature?
        false
      end

      # Which side of a fight it is on, which is what decides whether an aura's effect is for an ally or
      # an enemy.
      def side
        'characters'
      end

      # ------------------------------------------------------------------------------
      # What the rules engine reads

      def sources
        Effects.sheet_sources(@holder)
      end

      # The conditions their feats and class features grant for good: Abundant Vials' and the paragon
      # feats' quickened, Scion Transformation's clumsy. Derived, so they go with the feat.
      def permanent_conditions
        Effects.held_condition_grants(@holder)
      end

      def options(domains = nil)
        facts + RollOptions.active(@holder, domains)
      end

      def facts
        Effects.sheet_facts(@holder)
      end

      # What is true of it without asking what it is under - which is what those facts are built from.
      def base_facts
        Effects.sheet_character_facts(@holder)
      end

      # What the neutral `sheet` lists under the saves: what is theirs for good. Their encounter state
      # (`e/sheet`) lists everything they are under there.
      def sheet_iwr
        IWR.permanent(@holder)
      end

      def context
        Effects.sheet_context(@holder)
      end

      def figure(kind, name = nil, options = [], extra = [])
        Stat.of(@holder, kind, name, options, extra)
      end

      # What alters the things it has: its feats, class features and items as well as what it is under.
      def alteration_sources
        Effects.heritage(@holder) + Effects.feats(@holder) + Effects.features(@holder) + Effects.actions(@holder) + Effects.items(@holder)
      end

      def carries_items?
        true
      end

      # A character's rules write derived values to the sheet: Rage's temporary hit points.
      def derives_sheet?
        true
      end

      # What heals it as its turn starts, from any source it has.
      def turn_healing
        context = self.context
        options = self.options

        sources.flat_map do |source|
          Rules.of_kind(source, 'FastHealing').select { |row| Predicate.test(row['predicate'], options) }
                                              .map { |row| Rules.contribute(row, source, context.merge('item' => source['item'] || {})) }
                                              .compact
        end
      end

      # Its own sources beyond what it is under, which project its auras: a character's feats and class
      # features (Champion's Aura, Eternal Bane).
      def ability_sources
        Effects.feats(@holder) + Effects.features(@holder)
      end

      # ------------------------------------------------------------------------------
      # Hit points

      NONLETHAL = 'item:trait:nonlethal'.freeze

      def hit_points
        @holder.hp ? "#{Pf2eHP.get_current_hp(@holder)} / #{Pf2eHP.get_max_hp(@holder)}" : '---'
      end

      # `[ left, most ]`, without temporary hit points, or nothing for someone with no hit points kept.
      def hit_point_counts
        @holder.hp ? [ Pf2eHP.get_current_hp(@holder), Pf2eHP.get_max_hp(@holder) ] : nil
      end

      # The damage they have taken and the temporary hit points they have left, which is what a hit moves.
      def standing
        hp = Pf2eHP.get_hp_obj(@holder)

        [ hp.damage.to_i, hp.temp_hp.to_i ]
      end

      def stand_at(damage, temp_hp)
        Pf2eHP.get_hp_obj(@holder).update(:damage => damage, :temp_hp => temp_hp)
      end

      # The shield they have equipped.
      def shield
        Pf2egear::Inventory.held(@holder, 'shields').find(&:equipped)
      end

      def has_action?(name)
        Actions.owned?(@holder, name)
      end

      # ------------------------------------------------------------------------------
      # Who hears about it

      # A player is told their own turn has come; a creature's reminder is the GM's.
      def hears_own_turn?
        true
      end

      # `why` is what changed the amount: their immunities, weaknesses, and resistances, as IWR.told gives them.
      def notify_damage(amount, source, why = [])
        message = why.any? ?
          t('pf2e.you_took_damage_why', :amount => amount, :source => source, :why => why.join(', ')) :
          t('pf2e.you_took_damage', :amount => amount, :source => source)

        Login.notify person, :pf2_damage, message, 0
      end

      # The player behind it, who is told things.
      def person
        @holder
      end

      # What names it among everyone an aura or a rule might mean.
      def key
        @holder.id.to_s
      end

      def reminder_lines
        []
      end

      # ------------------------------------------------------------------------------
      # Acting

      # Whether it may use a catalogue action: the basic ones, and what its feats and features give it.
      def may_use(name)
        Actions.usable(@holder, name)
      end

      # Its attacks by what a player would call them: the weapons equipped, unarmed attacks, and what a
      # feat or an item granted. A battle form, or a stance whose attack replaces all others, leaves only
      # its own.
      def attacks
        return [] if BattleForms.strikeless?(@holder)

        granted = Pf2eCombat.granted_strikes(@holder).map { |one| [ [ one['name'] ], one ] }
        only = granted.select { |_names, one| one['replace_all'] }

        return only if only.any?

        weapons = Pf2egear::Inventory.held(@holder, 'weapons').select(&:equipped)
                                     .reject { |weapon| Pf2eCombat.rune_lender?(weapon.name) }.map do |weapon|
          [ [ weapon.name, weapon.nickname ].compact, Pf2eCombat.attack_descriptor(@holder, weapon) ]
        end

        unarmed = (@holder.combat&.unarmed_attacks || {}).map do |name, info|
          [ [ name ], Pf2eCombat.unarmed_descriptor(name, info, Pf2eCombat.get_unarmed_prof(@holder, name, info), @holder) ]
        end

        # Of two bombs alike, the one that will not last is the one thrown.
        carried = Equipment.soonest_first(Pf2egear::Inventory.held(@holder, 'consumables'))
        bombs = carried.select { |item| Consumables.bomb?(item.name) }.map do |item|
          [ [ item.name ], Pf2eCombat.bomb_descriptor(@holder, item) ]
        end

        weapons + unarmed + granted + bombs
      end

      # The attack as made with the weapon in two hands, where that deals more: nothing where it does not.
      def two_handed(attack)
        weapon = Pf2egear::Inventory.held(@holder, 'weapons').find { |one| one.id.to_s == attack['id'].to_s }

        weapon && weapon.wp_damage_2h ? Pf2eCombat.attack_descriptor(@holder, weapon, true) : nil
      end

      def strike_damage(attack, check, critical)
        degree = critical ? Degree::CRITICAL_SUCCESS : Degree::SUCCESS
        instances = Damage.of(@holder, attack, check.options + [ "check:outcome:#{Degree::SLUGS[degree]}" ])['instances']

        DamageRoll.of_instances(instances, critical, attack)
      end

      def critical_specialization(attack)
        Pf2e.crit_spec_consequences(@holder, attack)
      end

      # Its equipped weapons with any of these traits: a trip weapon lends its rune to Trip.
      def weapons_with_traits(traits)
        Pf2egear::Inventory.held(@holder, 'weapons').select(&:equipped).select do |one|
          (Array(one.traits).map { |trait| Domains.slug(trait) } & Array(traits)).any?
        end
      end

      def proficiency(kind, name)
        kind == 'skill' ? Pf2eSkills.rolling_prof(@holder, name).to_s.downcase : 'trained'
      end

      # A character's spell is spent through their magic, which answers with the casting; that is it.
      def casting(_spell, cast)
        cast
      end

      def spends_spells?
        true
      end

      # Whether it may cast the spell at all: a character's magic says, when the spell is spent.
      def lists_spell?(_spell)
        true
      end

      # Which record an effect it is under belongs to.
      def effect_owner_field
        :character
      end

      # And which an item it carries belongs to.
      def item_owner_field
        :character
      end
    end

    # A character as they stand in an encounter: the character, with the encounter's state in place of
    # their own (`Pf2eCombatantState`).
    class EncounterCharacterActor < CharacterActor
      def person
        @holder.character
      end

      def key
        "state-#{@holder.id}"
      end

      def encounter
        @holder.encounter
      end

      # How to have their familiar and animal companion act, where they are here with them.
      def reminder_lines
        found = @holder.encounter
        row = found && Combatants.rows(found).find { |one| one['state'].to_s == @holder.id.to_s }
        return [] unless row

        familiars = Combatants.minions_of(found, row['id'], 'familiar').map do |one|
          t('pf2e.familiar_turn_reminder', :name => one['name'], :ref => "##{one['id']}")
        end

        companions = Combatants.minions_of(found, row['id'], 'companion').flat_map do |one|
          npc = Combatants.holder_of(one)
          ref = "##{one['id']}"
          alone = Companion::Minion.independent?(npc)
          lines = [ t(alone ? 'pf2e.companion_turn_reminder_independent' : 'pf2e.companion_turn_reminder', :name => one['name'], :ref => ref) ]
          lines << t('pf2e.companion_turn_reminder_cry', :ref => ref) if Companion::Minion.cry?(npc)
          lines
        end

        familiars + companions
      end

      def sheet_iwr
        IWR.of(@holder)
      end

      def effect_owner_field
        :state
      end

      def item_owner_field
        :state
      end
    end

    class CreatureActor < Actor
      def creature?
        true
      end

      def side
        'creatures'
      end

      # ------------------------------------------------------------------------------
      # What the rules engine reads

      def sources
        Npcs.sources(@holder)
      end

      # A creature has no sheet; its stat block's, as it stands.
      def sheet_iwr
        Npcs.iwr(@holder)
      end

      def options(domains = nil)
        Npcs.options(@holder, domains)
      end

      def facts
        Npcs.facts(@holder)
      end

      def base_facts
        [ "self:level:#{@holder.pf2_level}" ] + Effects.named('self:trait', @holder.pf2_traits)
      end

      def context
        Npcs.context(@holder)
      end

      def figure(kind, name = nil, options = [], _extra = [])
        Npcs.stat(@holder, kind, name, options)
      end

      # A creature carries nothing and has no feats; only what it is under alters.
      def alteration_sources
        []
      end

      def carries_items?
        false
      end

      # Its figures are its stat block's; there is no sheet to write to.
      def derives_sheet?
        false
      end

      def turn_healing
        Npcs.healing(@holder)
      end

      def ability_sources
        Npcs.ability_sources(@holder)
      end

      # ------------------------------------------------------------------------------
      # Hit points

      def damage(amount, kind = nil, is_dm: nil, critical: false, continuing: false, about: [], once: nil)
        Npcs.damage(@holder, amount, kind, about, :once => once)
      end

      def heal(amount, _options = [])
        Npcs.heal(@holder, amount)
      end

      # Dead at a stroke: all its hit points gone.
      def slay!
        @holder.update(:damage => @holder.max_hp.to_i, :temp_hp => 0)
      end

      def hit_points
        "#{@holder.hp_left} / #{@holder.max_hp}"
      end

      def hit_point_counts
        [ @holder.hp_left, @holder.max_hp ]
      end

      def standing
        [ @holder.damage.to_i, @holder.temp_hp.to_i ]
      end

      def stand_at(damage, temp_hp)
        @holder.update(:damage => damage, :temp_hp => temp_hp)
      end

      def permanent_conditions
        Npcs.permanent_conditions(@holder)
      end

      def reactions?
        Npcs.reactions?(@holder)
      end

      # Its stat block's shield, with what this one of it has taken.
      def shield
        Npcs.shield(@holder)
      end

      def has_action?(name)
        !own_ability(name).nil?
      end

      # ------------------------------------------------------------------------------
      # Who hears about it

      def hears_own_turn?
        false
      end

      def notify_damage(_amount, _source, _why = [])
      end

      # A creature carries nothing of its own; what it has is its stat block's.
      def item_owner_field
        :character
      end

      # Nobody plays a creature; the GM hears for it.
      def person
        nil
      end

      def key
        "npc-#{@holder.id}"
      end

      # Its Strikes, and the command that makes one.
      # Its Strikes, ready to type - or, with no hit points left, that it has fallen and how to clear it.
      def reminder_lines
        return [ t('pf2e.turn_down', :name => @holder.name, :ref => "##{@holder.number}") ] unless @holder.hp_left.to_i.positive?

        strikes = Npcs.strikes(@holder).map { |one| "#{one['name']} #{StatBlock.signed(one['bonus'])}" }

        strikes.any? ? [ t('pf2e.turn_npc_strikes', :strikes => strikes.join(', '), :ref => "##{@holder.number}") ] : []
      end

      # ------------------------------------------------------------------------------
      # Acting

      # The actions anyone may use. Its own abilities are found by name before this is asked; anything
      # else is the GM's to force.
      def may_use(name)
        return Ok.new(:state => name) if Actions.info(name)['for'] == 'everyone'

        Err.new(:not_creatures, 'pf2e.action_not_creatures', 'action' => name, 'actor' => @holder.name)
      end

      def own_ability(term)
        own_abilities.find { |one| one['name'].casecmp?(term.to_s.strip) }
      end

      def own_abilities
        Array(@holder.stat_block['actions'])
      end

      def follow_up(term)
        Acting::FOLLOW_UPS[Domains.slug(term)]
      end

      def attacks
        Npcs.strikes(@holder).map { |one| [ [ one['name'] ], one ] }
      end

      # A Strike with the `two-hand-d12` trait, at that die.
      def two_handed(attack)
        die = WeaponTraits.traits(attack).filter_map { |trait| trait[/\Atwo-hand-(d\d+)\z/, 1] }.first
        first, *rest = Array(attack['damage'])

        die && first ? attack.merge('damage' => [ [ first[0].to_s.sub(/d\d+/, die), first[1], first[2] ] ] + rest) : nil
      end

      # The stat block's formula for the Strike, and what its rules and its traits add to it.
      def strike_damage(attack, check, critical)
        extras = Npcs.strike_damage(@holder, attack, check.options) + Array(attack['bonus_damage']).map do |row|
          { 'formula' => row['value'].to_s, 'type' => WeaponTraits.kind(attack), 'category' => row['category'], 'bucket' => 'doubling' }
        end

        DamageRoll.merged(DamageRoll.of_formulas(attack['damage'], critical, attack) +
                          DamageRoll.of_extras(extras, critical))
      end

      def weapons_with_traits(_traits)
        []
      end

      def proficiency(_kind, _name)
        'trained'
      end

      # Its spellcasting that holds the spell, or the first it has.
      def casting(spell, _cast)
        Npcs.casting(@holder, spell)
      end

      # Its spells are its stat block's, cast as often as the GM says.
      def spends_spells?
        false
      end

      def lists_spell?(spell)
        Npcs.lists_spell?(@holder, spell)
      end

      # The rank the stat block lists the spell at; a cantrip is half its level, rounded up.
      def listed_spell_rank(spell)
        listed = Npcs.casting(@holder, spell)
        rank = (listed && listed['spells'] || {}).find do |_rank, names|
          names.any? { |one| Npcs.spell_base(one).casecmp?(Npcs.spell_base(spell)) }
        end&.first

        return nil unless rank
        return (@holder.pf2_level / 2.0).ceil.clamp(1, 10) if rank.to_s == '0'

        rank.to_i
      end

      def effect_owner_field
        :npc
      end
    end

    # What a familiar and an animal companion share: a creature record whose figures come from its master,
    # fighting on its master's side, with no reactions, acting in its master's turn.
    module MasterSide
      def side
        'characters'
      end

      def reactions?
        false
      end

      # Its master hears what it took, as a player hears their own damage. It isn't their `person`: that
      # would let it spend their Hero Points and stand in for them in their picks.
      def notify_damage(amount, source, why = [])
        master = @holder.master&.character
        return unless master

        key = "pf2e.#{minion_kind}_took_damage"
        message = why.any? ?
          t("#{key}_why", :name => @holder.name, :amount => amount, :source => source, :why => why.join(', ')) :
          t(key, :name => @holder.name, :amount => amount, :source => source)

        Login.notify master, :pf2_damage, message, 0
      end
    end

    # A familiar in an encounter (`Familiar::Block`), acting as a minion (`Familiar::Minion`).
    class FamiliarActor < CreatureActor
      include MasterSide

      def minion_kind
        'familiar'
      end

      def turn_actions
        Familiar::Minion.turn_actions(@holder)
      end

      # Destroyed: a homunculus's Blood Link hurts its master.
      def fallen(out)
        Familiar::Minion.destroyed!(@holder, out)
      end
    end

    # An animal companion in an encounter (`Companion::Block`), acting as a minion (`Companion::Minion`).
    class CompanionActor < CreatureActor
      include MasterSide
      # At 0 Hit Points it is knocked out and dying, as a character is, on its own record.
      include DiesAsCharacter

      def minion_kind
        'companion'
      end

      def hit_point_record
        @holder
      end

      # An encounter never writes its master's sheet, so staff record the death there (`companion/dead`),
      # which opens its replacement.
      def death_note
        master = @holder.master&.character
        master ? Telling.event('pf2e.companion_died', :name => @holder.name, :char => master.name) : nil
      end

      def turn_actions
        Companion::Minion.turn_actions(@holder)
      end
    end
  end
end
