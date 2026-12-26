module AresMUSH
  module Pf2e

    # What an option of a choice offers, in a sentence or two, for an option without a card
    # (`ChargenOptions.option_key`). It comes from the first of these that has something:
    #
    # - the table the choice's list is drawn from: domains, lessons, bloodlines, orders, muses, ancestries,
    #   weapon groups, deities;
    # - the option's own entry in the feat's text ("**Claw** 1d4 slashing"), after the choice's `entry_lead`;
    # - what the option's grants give.
    #
    # `pf2e_option_text` then adds what none of them can say, by the option's name or by the choice's and the
    # option's. An option whose name says it all (a skill, a kind of terrain) has no text.
    module OptionText

      def self.of(char, choice, block, option)
        return nil unless block.is_a?(Hash)

        option = option.to_s
        feat = (Global.read_config('pf2e_feats') || {})[choice.to_s] || {}
        found = if block['from'] then from_source(char, choice, block, option)
                elsif block['from_weapon_groups'].is_a?(Hash) then weapon_group(block['from_weapon_groups'], option)
                elsif block['from_skills'].is_a?(Hash) then block['from_skills']['skills'] && sentence_about(feat, option)
                elsif block['options'].is_a?(Hash) then named(char, feat, block, option)
                end

        [ found, added(choice, option), reminder(feat, option) ].reject(&:blank?).join(' ').presence
      end

      DOMAIN_LISTS = %w(deity_domains mystery_domains held_domains).freeze

      # What the option offers under a label of its own, each shown on its own line: a domain's two spells.
      def self.facts(block, option)
        info = block.is_a?(Hash) && DOMAIN_LISTS.include?(block['from'].to_s.downcase) && Pf2e.domain_table[option.to_s]
        return [] unless info

        [ { label: t('pf2e.option_text_domain_initial'), value: info['initial'] },
          { label: t('pf2e.option_text_domain_advanced'), value: info['advanced'] } ]
      end

      # ------------------------------------------------------------------------------
      # Lists drawn from a table
      # ------------------------------------------------------------------------------

      def self.from_source(char, choice, block, option)
        case block['from'].to_s.downcase
        when *DOMAIN_LISTS then (Pf2e.domain_table[option] || {})['description']
        when 'lessons' then lesson(option)
        when 'other_specialties' then other_specialty(char, block, option)
        when 'chosen_specialties' then specialty_focus(char, block, option)
        when 'specialty_options' then bloodline_option(char, choice, option)
        when 'ancestries' then list('pf2e.option_text_ancestry', Global.read_config('pf2e_ancestry', option, 'adopted_feats'))
        when 'mystery_deities' then list('pf2e.option_text_deity', Pf2e.deity_cleric_spells(option).sort)
        end
      end

      def self.lesson(option)
        _lesson, hex, spell = Pf2e.lesson_for_label(option)

        hex && t('pf2e.option_text_lesson', :hex => hex, :spell => spell)
      end

      # Another bloodline's blood magic, or the 1st-level feat another order or muse gives.
      def self.other_specialty(char, block, option)
        if block['shares_blood_magic']
          magic = specialty(char, option)['blood_magic']
          return magic.is_a?(Hash) ? "#{magic['name']}: #{magic['text']}" : nil
        end

        feat = block['grants_specialty_feat'] && Pf2e.specialty_first_feat(char, option)
        feat ? gains(feat) : nil
      end

      def self.specialty_focus(char, block, option)
        return nil unless block['grants_specialty_focus']

        focus = specialty(char, option).dig('chargen', 'magic_stats', 'focus_spell')
        return nil unless focus.is_a?(Hash)

        type, spells = focus.first
        t('pf2e.option_text_focus', :spell => Array(spells).first, :type => type)
      end

      # A dragon or an element, for the bloodline picked in the choice's first step: the damage its blood magic
      # deals, and the gift spells it has.
      def self.bloodline_option(char, choice, option)
        bloodline, = Pf2e.specialty_and_option(char, Pf2e.choice_labels_for(char, choice))
        return nil unless bloodline

        info = specialty(char, bloodline)
        damage = ((info['blood_magic'] || {})['damage_by_choice'] || {})[option]
        spells = info['choice_spells'] && Global.read_config('pf2e_subclass', info['choice_spells'], option)

        [ damage && t('pf2e.option_text_blood_damage', :type => damage),
          list('pf2e.option_text_gift_spells', spells.is_a?(Hash) ? spells.values : nil) ].compact.join(' ')
      end

      def self.specialty(char, name)
        Global.read_config('pf2e_specialty', (char.pf2_base_info || {})['charclass'].to_s, name.to_s) || {}
      end

      def self.weapon_group(filter, group)
        wanted = Array(filter['category']).map { |category| category.to_s.downcase }
        names = (Global.read_config('pf2e_weapons') || {}).select do |_name, info|
          info.is_a?(Hash) && info['group'].to_s == group && wanted.include?(info['category'].to_s.downcase)
        end

        list('pf2e.option_text_weapons', names.keys.sort, :category => wanted.map(&:capitalize).to_sentence)
      end

      def self.list(key, names, **words)
        names = Array(names).compact.map(&:to_s)

        names.empty? ? nil : t(key, :names => names.to_sentence, **words)
      end

      # ------------------------------------------------------------------------------
      # The feat's own words
      # ------------------------------------------------------------------------------

      def self.named(char, feat, block, option)
        entry_for(feat, block, option) || resistance(feat, option) || granted(char, Pf2e.choice_option_def(block, option))
      end

      # The feat's bold entry for the option: "**Claw** 1d4 slashing (agile, finesse)".
      def self.entry_for(feat, block, option)
        found = feat['shortdesc'].to_s[/\*\*#{Regexp.escape(option)}\*\*\s*(.+?)(?=%r|\*\*|\z)/m, 1]
        return nil unless found

        words = plain(found).sub(/[;.]\z/, '')
        lead = block['entry_lead']

        "#{lead ? "#{lead}: #{words}" : words}."
      end

      # The feat's sentence that starts with the option: "Nature allows you to contact the spirits of nature...".
      def self.sentence_about(feat, option)
        found = feat['shortdesc'].to_s[/(?:\A|[.] |%r)(#{Regexp.escape(option)} [^.]*[.])/, 1]

        found && plain(found)
      end

      def self.plain(text)
        text.gsub(/%[rt]/, ' ').delete('*').squeeze(' ').strip
      end

      # The resistance a feat's rules give to whichever damage type is picked (Nephilim Resistance).
      def self.resistance(feat, option)
        rules = Array(feat['rules']).select { |rule| rule.is_a?(Hash) }
        types = rules.flat_map { |rule| rule['key'] == 'ChoiceSet' ? Array(rule['choices']) : [] }.map { |one| one['value'].to_s if one.is_a?(Hash) }
        rule = rules.find { |one| one['key'] == 'Resistance' && one['type'].to_s.include?('rulesSelections') && one['value'].is_a?(Integer) }

        rule && types.include?(option.downcase) ? t('pf2e.option_text_resistance', :value => rule['value'], :type => option.downcase) : nil
      end

      # ------------------------------------------------------------------------------
      # What an option's grants give
      # ------------------------------------------------------------------------------

      # Nil when any part of it has no words here, since a line that left something out would mislead.
      def self.granted(char, named)
        return nil unless named.is_a?(Hash)

        said = (named['grants'] || {}).map { |kind, value| gift(char, kind.to_s, value, named['at_level'] || {}) }
        said += Array(named['movement']).flat_map(&:to_a).map { |kind, feet| t('pf2e.option_text_speed', :kind => kind, :feet => feet) }

        said.empty? || said.any?(&:nil?) ? nil : said.join(' ')
      end

      def self.gift(char, kind, value, later)
        case kind
        when 'skill' then Array(value).map { |skill| skill(char, skill.to_s) }.join(' ')
        when 'special' then gains(Array(value).map { |sense| sense.to_s.sub(/\A[A-Z]/, &:downcase) }.to_sentence)
        when 'combat_stats' then proficiency(value, later)
        when 'magic_stats' then magic(value)
        end
      end

      def self.gains(what)
        t('pf2e.option_text_gains', :what => what)
      end

      # A skill the character is trained in already becomes a free one, as `grant_skills` gives it.
      def self.skill(char, skill)
        t(Pf2e.skill_reopens?(char, skill) ? 'pf2e.option_text_skill_held' : 'pf2e.option_text_skill', :skill => skill)
      end

      # A save or Perception at a rank, and the one later increase to it.
      def self.proficiency(stats, later)
        what, rank = ranked(stats)
        return nil unless what

        level, raised = later.first
        _what, then_rank = ranked((raised || {})['combat_stats'])
        words = { :rank => AdvanceFeatGains.rank_words(rank), :what => what }

        return t('pf2e.option_text_rank', **words) unless then_rank

        t('pf2e.option_text_rank_then', **words, :later => AdvanceFeatGains.rank_words(then_rank), :level => Lookup.ordinal(level.to_i))
      end

      def self.ranked(stats)
        return nil unless stats.is_a?(Hash) && stats.size == 1
        return [ 'Perception', stats['perception'].to_s ] if stats['perception']

        saves = stats['saves']
        saves.is_a?(Hash) && saves.size == 1 ? [ "#{saves.keys.first.capitalize} saves", saves.values.first.to_s ] : nil
      end

      # Innate spells, or the tradition and attribute a class's focus spells use (Qi Tradition).
      def self.magic(stats)
        return innate(stats['innate_spell']) if stats.keys == [ 'innate_spell' ] && stats['innate_spell'].is_a?(Hash)
        return nil unless stats.keys.sort == %w(spell_abil tradition) && stats['tradition'].is_a?(Hash)

        t('pf2e.option_text_qi', :tradition => stats['tradition'].keys.first, :attribute => stats['spell_abil'])
      end

      def self.innate(spell)
        names = Array(spell['name'])
        tradition = Pf2e.with_article(spell['tradition'])
        cantrip = spell['level'].to_s == 'cantrip'
        words = { :tradition => tradition, :attribute => spell['cast_stat'] }

        return cantrip ? t('pf2e.option_text_innate_open', **words) : nil if names == [ 'open' ]
        return t('pf2e.option_text_innate_cantrip', **words, :names => names.to_sentence) if cantrip

        t('pf2e.option_text_innate', :names => names.to_sentence, :rank => Lookup.ordinal(spell['level'].to_i),
                                     :tradition => spell['tradition'], :attribute => spell['cast_stat'], :count => names.size)
      end

      # ------------------------------------------------------------------------------
      # Written text
      # ------------------------------------------------------------------------------

      def self.added(choice, option)
        table = Global.read_config('pf2e_option_text') || {}
        own = table[choice.to_s]

        own.is_a?(Hash) ? own[option] : (table[option] if table[option].is_a?(String))
      end

      # A lent heritage's reminder, as the sheet shows it (Sil Atavism).
      def self.reminder(feat, option)
        feat['heritage_reminder'] ? (Global.read_config('pf2e_heritage', option) || {})['reminder'] : nil
      end
    end
  end
end
