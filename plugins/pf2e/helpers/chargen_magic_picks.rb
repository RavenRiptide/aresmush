module AresMUSH
  module Pf2e

    # The chargen spell picks `addspell` makes: a spell for the class's spellbook or repertoire, an innate spell,
    # and a Staff Nexus makeshift staff's spells. `ChargenStep` runs each after its checks and inside one
    # journal step, so the command and the portal share them.
    #
    # Each answers an Ok whose state names the spell (for the journal's words) and whose message is what the
    # command prints, or an Err. The magic helpers render their own refusals, which travel as `pf2e.cg_step_text`.
    module ChargenMagicPicks

      # `{ 'class' => 'witch', 'rank' => '1', 'spell' => 'Fear' }`, with `old` to replace a spell already in
      # the list, and `gate` for a pick only some spells pass (`addspell/<gate>`).
      def self.learn_spell(char, args)
        charclass = InputFormatter.titlecase_arg(args['class'])
        level = level_of(args['rank'])
        old = args['old'].presence

        refused = if args['gate'].present?
                    Pf2emagic.select_gated_spell(char, charclass, level, old, args['spell'], args['gate'], false, true)
                  else
                    Pf2emagic.select_spell(char, charclass, level, old, args['spell'], false, true)
                  end
        return said_err(:spell_refused, refused) if refused

        Ok.new(:state => { 'spell' => spell_name(args['spell']), 'old' => old && Pf2emagic.get_spells_by_name(old).first,
                           'list' => list_word(char, charclass) })
          .with_message('pf2emagic.cg_spell_select_ok')
      end

      # `{ 'rank' => '0', 'spell' => 'Daze' }`, filling the first innate spell still to choose, or with `old`
      # replacing one.
      def self.learn_innate_spell(char, args)
        old = args['old'].presence
        refused = Pf2emagic.select_innate_spell(char, level_of(args['rank']), old, args['spell'], true)
        return said_err(:spell_refused, refused) if refused

        Ok.new(:state => { 'spell' => spell_name(args['spell']), 'old' => old && Pf2emagic.get_spells_by_name(old).first })
          .with_message('pf2emagic.cg_spell_select_ok')
      end

      # `{ 'rank' => 'cantrip', 'spell' => 'Daze' }`: the makeshift staff's spell at that rank, from the
      # spellbook, or with `old` the one it replaces.
      def self.choose_makeshift_spell(char, args)
        outcome = Staves.choose_makeshift!(char, level_of(args['rank']), args['old'].presence, args['spell'])
        return outcome if outcome.err?

        outcome.with_message('pf2e.staff_makeshift_picked', 'spell' => outcome.state['spell'], 'slot' => outcome.state['slot'])
      end

      # 'cantrip' for rank 0 (or a word that isn't a number), and the rank as text otherwise.
      def self.level_of(rank)
        rank.to_s.to_i.zero? ? 'cantrip' : rank.to_s.to_i.to_s
      end

      def self.spell_name(term)
        (Global.read_config('pf2e_spells') || {}).keys.find { |name| name.casecmp?(term.to_s.strip) } || term.to_s
      end

      # What the player calls the list a class keeps: a repertoire for a spontaneous caster, a spellbook for a
      # prepared one, and the familiar's spells where the familiar is the spellbook (a witch's).
      def self.list_word(char, charclass)
        return t('pf2e.cg_step_list_repertoire') if Pf2emagic.get_caster_type(charclass) == 'spontaneous'
        return t('pf2e.cg_step_list_familiar') if (Familiar.main_source(char) || {})['kind'] == 'spellbook'

        t('pf2e.cg_step_list_spellbook')
      end

      def self.said_err(code, text)
        Err.new(code, 'pf2e.cg_step_text', 'text' => text)
      end
    end
  end
end
