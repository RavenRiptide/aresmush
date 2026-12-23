module AresMUSH
  module Pf2e

    # What a level-up has settled so far, as the portal's Level Advancement tab shows it: a group for each kind of
    # pick, laid out as chargen's tab lays out the same picks, and then whatever else the level writes (its
    # proficiencies and spellcasting) as plain rows in the game's own labels. Picks still open are left out; the
    # tab lists those under What's Left.
    #
    # Each group is `{ heading:, rows: }`. A row is `{ label:, items: }` for named things (a feat or spell opens
    # its card), `{ label:, text: }` for a value, or `{ label:, ranks: }` for a spell list, each rank as chargen's
    # `{ rank:, spells: }`. The last group, what else the level writes, is `{ heading:, tables: }` instead, each
    # table `{ caption:, rows: }` of value rows. On the tab, the Spells group also carries `lists`, the level's
    # repertoires and spellbooks with a row for each spell it chose.
    module AdvanceGroups

      CHOICES_LABEL = 'Choices'.freeze

      CLASS_FEATURE_ROWS = [
        [ [ 'charclass_feature', 'charclass_features' ], 'Features', 'charclass_features' ],
        [ [ 'action' ], 'Actions', 'action' ],
        [ [ 'reaction' ], 'Reactions', 'action' ]
      ].freeze

      # The archetype's picks a level stores as plain values, in the draft, with their labels.
      ARCHETYPE_FAITH_ROWS = [
        [ 'archetype_deity', 'Deity' ],
        [ 'archetype_edicts', 'Edicts' ],
        [ 'archetype_anathema', 'Anathema' ],
        [ 'archetype_sanctification', 'Sanctification' ]
      ].freeze

      SPELL_LISTS = [ [ 'repertoire', 'Repertoire' ], [ 'spellbook', 'Spellbook' ] ].freeze

      # Draft keys a group shows. Everything else the level writes goes in the plain rows.
      CLAIMED = (%w(feats charclass_feature\ option raise\ ability raise\ skill raise\ skill\ choice languages archetype_features
                    signature innate repertoire_swap retrains grants) +
                 CLASS_FEATURE_ROWS.flat_map(&:first) + ARCHETYPE_FAITH_ROWS.map(&:first) + SPELL_LISTS.map(&:first)).freeze

      # Draft keys that only hold other keys, so the plain rows start one level inside them.
      CONTAINERS = %w(combat_stats magic_stats).freeze

      INNATE = 'innate_spell'.freeze

      # The heading an archetype's class DC sits under in the draft, above the archetype's name.
      ARCHETYPE_CLASS_DCS = 'Archetype Class DCs'.freeze

      def self.of(char)
        groups(char.pf2_advancement, char.pf2_to_assign, :rank_after => AdvanceFeatGains.rank_after(char),
                                                         :spell_lists => AdvanceMagicControls.chosen_lists(char))
      end

      # `rank_after` answers the rank a skill reaches when it's raised, or nil. `spell_lists`, when given, are the
      # level's repertoires and spellbooks with their chosen spells (`AdvanceMagicControls.chosen_lists`), which the
      # Spells group carries as `lists` in place of those lists' rows, so each spell can be replaced.
      def self.groups(advancement, to_assign, rank_after:, spell_lists: nil)
        to_assign ||= {}
        adv = AdvanceChosen.prune_open_advancement(advancement || {})
        adv = adv.except(*SPELL_LISTS.map(&:first)) if spell_lists

        found = [
          [ 'Feats', feats(adv, to_assign) ],
          [ CHOICES_LABEL, choices(adv, to_assign) ],
          [ 'Attribute Boosts', boosts(adv) ],
          [ 'Skills', skills(adv, rank_after) ],
          [ 'Languages', listed(adv, 'languages', 'Languages', 'language') ],
          [ 'Class Features', class_features(adv) ],
          [ 'Archetype', archetype(adv, to_assign) ],
          [ 'Spells', spells(adv) ],
          [ 'Retrained Feats', retrains(adv) ],
          [ 'When You Finish This Level', plain_tables(adv) + feat_gains(adv, to_assign, rank_after), :tables ]
        ].map { |(heading, rows, key)| { heading: heading, (key || :rows) => rows } }

        spells = found.find { |group| group[:heading] == 'Spells' }
        spells[:lists] = spell_lists if spell_lists.present?

        found.reject { |group| (group[:rows] || group[:tables]).empty? && group[:lists].blank? }
      end

      def self.picked(value)
        Array(value).map(&:to_s).reject { |name| name.blank? || Pf2e.open_skill_token?(name) }
      end

      # One row of named things, or none when nothing is picked.
      def self.listed(adv, key, label, kind)
        names = picked(adv[key])
        names.empty? ? [] : [ { label: label, items: ProfileSheet.items(names, kind) } ]
      end

      def self.text_row(label, value)
        text = Array(value).map(&:to_s).reject(&:blank?).join(', ')
        text.empty? ? [] : [ { label: label, text: text } ]
      end

      # Feats by type, in chargen's order and words, each with the choice made for it.
      def self.feats(adv, to_assign)
        by_type = adv['feats']
        return [] unless by_type.is_a?(Hash)

        known = SheetView::FEAT_BUCKETS.map(&:first)
        order = known.select { |type| by_type.key?(type) } + (by_type.keys - known)

        order.filter_map do |type|
          names = picked(by_type[type])
          next if names.empty?

          label = SheetView::FEAT_BUCKETS.to_h.fetch(type) { type.to_s.titleize }
          items = names.map { |name| ProfileSheet.item(name, 'feat', AdvanceChosen.feat_choice_label(name, to_assign['feat_choices'] || {})) }

          { label: label, items: items }
        end
      end

      # A class feature's option, and what was picked for each feat's choice.
      def self.choices(adv, to_assign)
        options = adv[AdvanceChosen::CLASS_OPTION_ADV_KEY]
        options = options.is_a?(Hash) ? options.select { |_feature, option| option.is_a?(String) } : {}

        made = to_assign['feat_choices'].is_a?(Hash) ? to_assign['feat_choices'] : {}

        (options.map { |feature, option| [ feature, [ option ] ] } + made.map { |name, picks| [ name, picked(picks) ] })
          .reject { |(_name, picks)| picks.empty? }
          .map { |(name, picks)| { label: name.to_s, items: ProfileSheet.items(picks, 'choice') } }
      end

      def self.boosts(adv)
        listed(adv, 'raise ability', 'Boosts', 'attribute')
      end

      def self.skills(adv, rank_after)
        (picked(adv['raise skill']) + picked(adv['raise skill choice'])).map do |skill|
          { label: skill, text: rank_after.call(skill).to_s.titleize }
        end
      end

      def self.class_features(adv)
        CLASS_FEATURE_ROWS.flat_map do |(keys, label, kind)|
          names = keys.flat_map { |key| picked(adv[key]) }
          names.empty? ? [] : [ { label: label, items: ProfileSheet.items(names, kind) } ]
        end
      end

      def self.archetype(adv, to_assign)
        specialty = [ to_assign['archetype_specialty'] ] +
                    (to_assign['archetype specialty choice'].is_a?(Hash) ? to_assign['archetype specialty choice'].values.map { |entry| entry.is_a?(Hash) ? entry['choice'] : nil } : [])

        key_attribute = to_assign['archetype key ability']
        key_attribute = nil unless key_attribute.is_a?(String)

        text_row('Archetype', picked(to_assign['archetype'])) +
          listed(adv, 'archetype_features', 'Features', 'archetype_features') +
          text_row('Specialty', picked(specialty)) +
          text_row('Key Attribute', picked(key_attribute)) +
          ARCHETYPE_FAITH_ROWS.flat_map { |(key, label)| text_row(label, picked(adv[key])) }
      end

      def self.spells(adv)
        lists = SPELL_LISTS.map { |(key, label)| [ label, ChargenView.ranked(adv[key]) ] } +
                [ [ 'Innate Spells', ChargenView.ranked(innate_by_rank(adv['magic_stats'])) ],
                  [ 'Signature Spells', ChargenView.ranked(adv['signature']) ] ]

        rows = lists.reject { |(_label, ranks)| ranks.empty? }.map { |(label, ranks)| { label: label, ranks: ranks } }

        swap = adv['repertoire_swap']
        if swap.is_a?(Hash) && !swap['new'].blank?
          rows << { label: 'Spell Swap', text: t('pf2e.advance_web_spell_swap', :new => swap['new'], :old => swap['old']) }
        end

        rows
      end

      # The innate spells picked, as { rank => [ names ] }. The level's spellcasting stats hold an innate spell
      # either at the top or under the feat that gives it.
      def self.innate_by_rank(magic_stats)
        return {} unless magic_stats.is_a?(Hash)

        entries = magic_stats[INNATE].is_a?(Hash) ? [ magic_stats[INNATE] ] : magic_stats.values.filter_map { |stats| stats.is_a?(Hash) ? stats[INNATE] : nil }

        entries.each_with_object({}) do |entry, by_rank|
          next unless entry.is_a?(Hash)

          names = picked(entry['name'])
          next if names.empty?

          rank = entry['level'].to_s
          by_rank[rank] = Array(by_rank[rank]) + names
        end
      end

      def self.retrains(adv)
        Array(adv['retrains']).reject { |one| one['to'].blank? }.map do |one|
          { label: AdvanceChosen.retrained_feat(one), items: [ ProfileSheet.item(one['to'], 'feat') ] }
        end
      end

      # What the level's feats give, as the last table.
      def self.feat_gains(adv, to_assign, rank_after)
        rows = AdvanceFeatGains.rows(adv, to_assign, :rank_after => rank_after)

        rows.empty? ? [] : [ { caption: t('pf2e.advance_gain_heading'), rows: rows.map { |(feat, text)| { label: feat, text: text } } } ]
      end

      # Everything else the level writes, in the game's own words, as tables of a label beside a value: the values
      # at the top in one table with no caption, then a table for each heading values sit under, captioned with
      # the headings down to it.
      def self.plain_tables(adv)
        rest = adv.reject { |key, _value| CLAIMED.include?(key.to_s) }
        rest = rest.merge('magic_stats' => without_innate(rest['magic_stats'])) if rest['magic_stats'].is_a?(Hash)

        found = rest.flat_map do |key, value|
          next [] if value.blank?

          node = AdvanceChosen.node(key, value, 0)
          node['rows'] && CONTAINERS.include?(key.to_s) ? node['rows'].flat_map { |row| leaves(row, []) } : leaves(node, [])
        end

        by_heading = found.group_by { |(path, _text)| path[0..-2] }
        top = by_heading.delete([])

        tables = by_heading.map { |(above, values)| { caption: caption(above), rows: value_rows(values) } }
        top ? [ { caption: nil, rows: value_rows(top) } ] + tables : tables
      end

      # The headings down to a table's values, as one line. An archetype's class DC is called by the archetype's
      # name: "Barbarian Archetype Class DC".
      def self.caption(above)
        return "#{above.last} Class DC" if above.size == 2 && above.first == ARCHETYPE_CLASS_DCS

        above.join(', ')
      end

      def self.value_rows(values)
        values.map { |(path, text)| { label: path.last, text: text } }
      end

      def self.without_innate(magic_stats)
        return magic_stats.reject { |key, _value| key == INNATE } if magic_stats[INNATE].is_a?(Hash)

        magic_stats.each_with_object({}) do |(source, stats), kept|
          stats = stats.reject { |key, _value| key == INNATE } if stats.is_a?(Hash)
          kept[source] = stats unless stats.blank?
        end
      end

      # Each value under a node, as [ the headings down to it, its text ].
      def self.leaves(node, path)
        here = path + [ node['heading'] ]
        return node['rows'].flat_map { |row| leaves(row, here) } if node['rows']

        [ [ here, node['text'].to_s ] ]
      end
    end
  end
end
