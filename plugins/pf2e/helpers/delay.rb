module AresMUSH
  module Pf2e

    # Delay: someone whose turn has begun waits for a better moment. The rest of their turn does not
    # happen yet, but what ends it happens at once, and the order moves on without them. They come back
    # as another combatant's turn ends - the one they name, or whoever's turn was running when they said
    # so - and their initiative is directly after that one's from then on. Theirs is then the turn that
    # starts, with its actions again but nothing that comes with a turn's start, which they had already.
    # Their own turn coming round again with them still waiting is the delayed turn lost.
    module Delay

      NAME = 'Delay'.freeze
      KEY = 'delaying'.freeze

      # The turn they came back to: as it ends, what came with their turn's end has already happened.
      RETURNED = 'delay_returned'.freeze

      def self.of(holder)
        TurnState.of(holder)[KEY]
      end

      def self.act(scene, out)
        return Err.new(:no_encounter, 'pf2e.no_encounter_here') unless scene.encounter

        of(scene.actor.holder) ? wait_for(scene, out) : wait(scene, out)
      end

      # They wait, for the one named if they name one: no reaction until they return, and their turn's
      # end now.
      def self.wait(scene, out)
        label = scene.actor.label

        return Err.new(:not_turn, 'pf2e.delay_not_turn', 'actor' => label) unless ActiveEffects.current_turn(scene.encounter) == label

        after = scene.target ? anchor(scene, scene.target) : nil
        return after if after.is_a?(Err)

        TurnState.write(scene.actor.holder, KEY => { 'passed' => false, 'after' => after&.number, 'since' => Time.now.to_f }.compact,
                                            'turn' => TurnState.turn(scene.actor.holder).merge('reaction' => true))
        out['lines'] << (after ? Telling.event('pf2e.delay_begun_after', :actor => label, :after => after.label)
                               : Telling.event('pf2e.delay_begun', :actor => label))
        out['lines'].concat(Turns.ending(scene.encounter, label, scene.encounter.round))

        Ok.new(:state => out)
      end

      # Already waiting, they choose when to come back: after the one named, or after the turn running now.
      def self.wait_for(scene, out)
        after = scene.target ? anchor(scene, scene.target) : running(scene)
        return after if after.is_a?(Err)

        TurnState.write(scene.actor.holder, KEY => of(scene.actor.holder).merge('after' => after.number))
        out['lines'] << Telling.event('pf2e.delay_waits_for', :actor => scene.actor.label, :after => after.label)

        Ok.new(:state => out)
      end

      def self.running(scene)
        label = scene.actor.label
        current = ActiveEffects.current_turn(scene.encounter)

        return Err.new(:not_passed, 'pf2e.delay_not_passed', 'actor' => label) if current.nil? || current == label

        found = Combatants.all(scene.encounter).find { |one| one.label == current }

        found ? anchor(scene, found) : Err.new(:no_combatant, 'pf2e.no_combatant', 'target' => current)
      end

      # Who they can wait for: anyone else with a turn of their own, but not whoever goes directly before
      # them - waiting for that turn to end is waiting the whole round, and the delayed turn is lost.
      def self.anchor(scene, chosen)
        label = scene.actor.label

        return Err.new(:delay_self, 'pf2e.delay_self', 'actor' => label) if chosen.label == label
        return Err.new(:delay_minion, 'pf2e.delay_minion', 'target' => chosen.label) if chosen.minion?
        if Combatants.directly_before(scene.encounter, label) == chosen.label
          return Err.new(:delay_whole_round, 'pf2e.delay_whole_round', 'actor' => label, 'target' => chosen.label)
        end

        chosen
      end

      # The order is moving on from `ended`'s turn. The first who waited for it comes back, directly after
      # it, so theirs is the turn that starts; anyone else who waited for it now waits for them. Someone
      # whose own place comes next has waited the whole round, and loses the turn as it starts instead.
      # Answers who came back.
      def self.bring_back(encounter, ended)
        row = Combatants.order(encounter).find { |one| one['name'] == ended }
        return nil unless row

        waiting = Combatants.in_order(encounter).select do |one|
          held = one.holder && of(one.holder)
          held && held['after'] && held['after'].to_i == row['id'].to_i &&
            Combatants.directly_before(encounter, one.label) != ended
        end
        first, *rest = waiting.sort_by { |one| of(one.holder)['since'].to_f }

        return nil unless first

        Combatants.after(encounter, first.label, ended)
        TurnState.write(first.holder, KEY => of(first.holder).merge('returning' => true))
        rest.each { |one| TurnState.write(one.holder, KEY => of(one.holder).merge('after' => first.number)) }

        first.label
      end

      def self.returning?(holder)
        held = of(holder)

        held ? held['returning'] == true : false
      end

      # Their turn starts again where they came back: its actions, and what they lost to being stunned
      # as it first started, but nothing else that comes with a turn's start. The room hears their new
      # initiative, whole, as the order shows it.
      def self.returned(encounter, participant, holder, round)
        TurnState.started(holder, round, TurnState.turn(holder)['stunned'].to_i)
        TurnState.write(holder, KEY => nil, RETURNED => true)
        row = Combatants.order(encounter).find { |one| one['name'] == participant }

        [ Turns.event('pf2e.delay_returned', 'name' => holder.name, 'init' => row ? row['init'].to_f.to_i : '?') ]
      end

      # Whether the turn ending is the one they came back to, whose end came when they delayed.
      def self.returned_turn_ends?(holder)
        return false unless TurnState.of(holder)[RETURNED]

        TurnState.write(holder, RETURNED => nil)

        true
      end

      # Whether the order is moving on from someone who delayed, whose turn ended when they did.
      def self.passing?(holder)
        held = of(holder)

        return false unless held && !held['passed']

        TurnState.write(holder, KEY => held.merge('passed' => true))

        true
      end

      # Their turn has come round with them still waiting: the turn they delayed is lost.
      def self.lost(holder)
        TurnState.write(holder, RETURNED => nil) if TurnState.of(holder)[RETURNED]

        return [] unless of(holder)

        TurnState.write(holder, KEY => nil)

        [ Turns.event('pf2e.delay_lost', 'name' => holder.name) ]
      end
    end
  end
end
