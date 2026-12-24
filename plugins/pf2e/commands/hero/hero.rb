module AresMUSH
  module Pf2e

    # What the `hero` commands share: the scene the enactor is in, and the telling of its room and log.
    module HeroCommand
      def scene
        @scene ||= HeroPoints.scene_of(enactor)
      end

      def check_in_scene
        scene ? nil : t('pf2e.hero_no_scene')
      end

      # The encounter they stand in here, and their state in it.
      def encounter
        Combatants.encounter_here(enactor)
      end

      def standing
        found = encounter

        found ? CombatantStates.of(found, enactor) : nil
      end

      # The familiar or animal companion of theirs they name, to spend a Hero Point on behalf of; nothing
      # where they name none.
      def behalf
        return Ok.new(:state => nil) unless self.name

        HeroPoints.minion_of(encounter, enactor, self.name)
      end

      def tell_scene(message)
        SystemPrefix.emit(enactor_room, message, 'system', :ooc => true)
        SystemPrefix.log(scene, message, 'system', :ooc => true)
      end
    end

    # `hero` - the Hero Points you hold in the scene here, and what they do. Whoever runs the scene sees
    # the party's.
    class PF2HeroViewCmd
      include CommandHandler
      include HeroCommand

      def handle
        lines = [ t('pf2e.hero_held', :count => HeroPoints.held(scene, enactor), :most => HeroPoints.most) ]

        if HeroPoints.may_award?(scene, enactor)
          party = HeroPoints.party(scene).map { |char| "#{char.name} #{HeroPoints.held(scene, char)}" }
          lines = [ t('pf2e.hero_party', :list => party.empty? ? t('pf2e.hero_party_empty') : party.join(', ')) ]
        end

        client.emit_ooc (lines + [ t('pf2e.hero_uses', :cost => HeroPoints.rpp_cost) ]).join('%r')
      end
    end

    # `hero/award [<why>]` - whoever runs the scene gives the whole party a Hero Point.
    class PF2HeroAwardCmd
      include CommandHandler
      include HeroCommand

      attr_accessor :why

      def parse_args
        self.why = trim_arg(cmd.args)
      end

      def check_runs_it
        return nil unless scene

        HeroPoints.may_award?(scene, enactor) ? nil : t('pf2e.hero_not_runner')
      end

      def handle
        rows = HeroPoints.award!(scene)

        return client.emit_failure(t('pf2e.hero_party_empty')) if rows.empty?

        counts = rows.map { |name, before, after| before == after ? t('pf2e.hero_award_full', :name => name, :count => after) : "#{name} #{after}" }

        tell_scene t(self.why ? 'pf2e.hero_awarded_for' : 'pf2e.hero_awarded', :name => enactor.name, :why => self.why,
                                                                              :list => counts.join(', '))
      end
    end

    # `hero/reroll [<minion>]` and `hero/boost [<minion>]` - a Hero Point on your last check, or your
    # familiar's or animal companion's: roll it again and keep the second roll, or add 10 to a roll that
    # came up under 10.
    class PF2HeroFortuneCmd
      include CommandHandler
      include HeroCommand

      attr_accessor :name

      def parse_args
        self.name = trim_arg(cmd.args)
      end

      def handle
        mode = cmd.switch.to_s.downcase
        minion = behalf

        return if CharState.emit_error!(client, minion)

        found = HeroFortune.last_check(enactor, encounter, scene, minion.state)
        face = found.ok? ? HeroFortune.face_for(mode, found.state['row']) : found

        return if CharState.emit_error!(client, face)

        spent = HeroPoints.spend!(scene, enactor)

        return if CharState.emit_error!(client, spent)

        die = found.state['row']['faces'].first
        tell_scene minion.state ? t("pf2e.hero_spends_#{mode}_for", :name => enactor.name, :for => minion.state.name, :die => die) :
                                  t("pf2e.hero_spends_#{mode}", :name => enactor.name, :die => die)
        made = HeroFortune.again(enactor, found.state, face.state)

        if made.err?
          HeroPoints.refund!(scene, enactor)
          tell_scene t('pf2e.hero_kept', :name => enactor.name)

          return CharState.emit_error!(client, made)
        end

        client.emit_ooc t('pf2e.hero_left', :count => spent.state)
      end
    end

    # `hero/survive [<companion>]` - every Hero Point you hold, and at least one, not to die, or for your
    # animal companion not to.
    class PF2HeroSurviveCmd
      include CommandHandler
      include HeroCommand

      attr_accessor :name

      def parse_args
        self.name = trim_arg(cmd.args)
      end

      # Dying happens in an encounter, so it is someone standing in the one here who is saved.
      def handle
        minion = behalf

        return if CharState.emit_error!(client, minion)

        holder = minion.state || standing

        return client.emit_failure(t('pf2e.hero_not_dying')) unless holder

        saved = nil

        said = "#{enactor.name}: #{cmd.raw}"
        History.recording(encounter, said) { saved = HeroPoints.survive!(scene, enactor, holder) }

        return if CharState.emit_error!(client, saved)

        # What it cost is kept with the change, so the GM taking it back gives the points back.
        made = History.latest(encounter)
        made.update(:hero_spent => { enactor.name => saved.state }) if made && made.said == said

        tell_scene minion.state ? t('pf2e.hero_survives_for', :name => enactor.name, :for => minion.state.name) :
                                  t('pf2e.hero_survives', :name => enactor.name)
      end
    end

    # `hero/buy` - a Hero Point for RPP.
    class PF2HeroBuyCmd
      include CommandHandler
      include HeroCommand

      def handle
        bought = HeroPoints.buy!(scene, enactor)

        return if CharState.emit_error!(client, bought)

        tell_scene t('pf2e.hero_bought', :name => enactor.name, :cost => HeroPoints.rpp_cost, :count => bought.state)
      end
    end

    # `hero/give <name>` - one of your Hero Points to someone in the scene who has none.
    class PF2HeroGiveCmd
      include CommandHandler
      include HeroCommand

      attr_accessor :name

      def parse_args
        self.name = trim_arg(cmd.args)
      end

      def required_args
        [ self.name ]
      end

      def handle
        to = Character.find_one_by_name(self.name)

        return client.emit_failure(t('pf2e.char_not_found')) unless to

        given = HeroPoints.give!(scene, enactor, to)

        return if CharState.emit_error!(client, given)

        tell_scene t('pf2e.hero_given', :name => enactor.name, :to => to.name)
      end
    end
  end
end
