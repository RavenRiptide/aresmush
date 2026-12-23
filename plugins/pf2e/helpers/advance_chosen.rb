module AresMUSH
  module Pf2e

    # What a level-up has settled so far: the picks made and what the level gives outright, with every slot
    # still open left out. `advance/review` draws it as "Options So Far" and the portal's Level Advancement tab
    # sends it as plain text, so the two can't disagree.
    #
    # The answer is a tree of nodes. Each node has a `heading`, and either a `text` or `rows` of nodes under it.
    # A chosen innate spell's node also carries `spell`, because the review draws its details flush against
    # the heading.
    module AdvanceChosen

      # The draft keys whose open markers are slots still to fill.
      OPEN_SLOT_KEYS = %w(repertoire spellbook signature innate feats languages).freeze

      # A class feature option, which holds a list of options until one is chosen.
      CLASS_OPTION_ADV_KEY = 'charclass_feature option'.freeze

      # Draft key words, and what a player reads in their place.
      STAT_HEADING_LABELS = [
        [ 'charclass', 'class' ],
        [ 'spells per day', 'spell slots per day' ],
        [ 'addrepertoire', 'repertoire' ],
        [ 'addspellbook', 'spellbook' ],
        [ 'weapon prof', 'weapon proficiencies' ],
        [ 'armor prof', 'armor proficiencies' ],
        [ 'spell abil', 'spellcasting attribute modifier' ],
        [ 'cast stat', 'spellcasting attribute modifier' ],
        [ 'key abil', 'key attribute' ],
        [ 'prof', 'proficiency' ]
      ].freeze

      INNATE_SPELL_FIELDS = [
        [ 'level', 'Spell Rank' ],
        [ 'tradition', 'Tradition' ],
        [ 'cast_stat', 'Spellcasting Attribute Modifier' ]
      ].freeze

      # The deepest level of a nested hash that gets rows of its own. Anything below it is shown as text.
      DEEPEST = 3

      def self.of(char)
        tree(char.pf2_advancement, char.pf2_to_assign, :rank_after => AdvanceFeatGains.rank_after(char))
      end

      # `rank_after` answers the rank a skill reaches when it's raised.
      def self.tree(advancement, to_assign, rank_after: lambda { |_skill| 'trained' })
        to_assign = to_assign || {}
        adv = settled(advancement || {}, to_assign)

        adv.filter_map do |key, value|
          next if value.is_a?(Array) && value.empty?
          next feat_gains(adv, to_assign, rank_after) if key.to_s == 'grants'

          node(key, value, 0)
        end
      end

      # What the level's feats give, a row for each feat, or nil when they give nothing.
      def self.feat_gains(adv, to_assign, rank_after)
        rows = AdvanceFeatGains.rows(adv, to_assign, :rank_after => rank_after)

        rows.empty? ? nil : { 'heading' => t('pf2e.advance_gain_heading'), 'rows' => rows.map { |(feat, text)| { 'heading' => feat, 'text' => text } } }
      end

      # The draft with open slots pruned, the archetype picks made merged in, each feat shown with the choice
      # made for it, and each retrain made shown as the old feat and its replacement.
      def self.settled(advancement, to_assign)
        annotate_retrains(annotate_feat_choices(prune_open_advancement(advancement).merge(chosen_assignments(to_assign)), to_assign))
      end

      def self.node(key, value, depth)
        heading = format_stat_heading(key)

        if value.is_a?(Hash) && key.to_s == 'innate_spell' && (1..2).cover?(depth)
          { 'heading' => heading, 'spell' => true, 'rows' => innate_rows(value) }
        elsif value.is_a?(Hash) && depth < DEEPEST + 1
          { 'heading' => heading, 'rows' => value.map { |subkey, subvalue| node(subkey, subvalue, depth + 1) } }
        else
          { 'heading' => heading, 'text' => format_stat_value(value).to_s }
        end
      end

      # A chosen innate spell: its name, then what the slot is.
      def self.innate_rows(info)
        chosen = Array(info['name']).reject { |name| name.to_s.casecmp?('open') }
        named = chosen.any? ? [ { 'heading' => 'Name', 'text' => chosen.join(", ") } ] : []

        named + innate_detail_rows(info)
      end

      # What an innate spell slot is, which describes an open slot and a filled one alike.
      def self.innate_detail_rows(info)
        return [] unless info.is_a?(Hash)

        INNATE_SPELL_FIELDS.filter_map do |key, label|
          value = info[key]
          next if value.nil?

          text = key == 'level' ? format_spell_level_heading(value) : Array(value).map { |v| v.to_s.titleize }.join(", ")
          { 'heading' => label, 'text' => text }
        end
      end

      def self.chosen_assignments(to_assign)
        chosen = {}

        archetype = to_assign['archetype']
        chosen['archetype'] = archetype unless archetype.blank?

        specialty = to_assign['archetype_specialty']
        chosen['archetype_specialty'] = specialty unless specialty.blank? || open_slot?(specialty)

        specialty_choices = to_assign['archetype specialty choice']
        if specialty_choices.is_a?(Hash)
          made = specialty_choices.select do |_archetype, entry|
            entry.is_a?(Hash) && !open_slot?(entry['choice'])
          end

          chosen['archetype specialty choice'] = made unless made.empty?
        end

        chosen
      end

      def self.annotate_feat_choices(adv, to_assign)
        feats = adv['feats']
        chosen = to_assign['feat_choices']

        return adv unless feats.is_a?(Hash) && chosen.is_a?(Hash)

        annotated = feats.each_with_object({}) do |(type, names), hash|
          hash[type] = Array(names).map { |name| feat_choice_label(name, chosen) }
        end

        adv.merge('feats' => annotated)
      end

      def self.feat_choice_label(name, chosen)
        key = chosen.keys.find { |k| k.to_s.casecmp?(name.to_s) }
        labels = key ? Array(chosen[key]) : []

        return name if labels.empty?

        "#{name} (#{labels.join(', ')})"
      end

      # Each retrain made as "Familiar to Reach Spell". One still waiting for its replacement is left out.
      def self.annotate_retrains(adv)
        return adv unless adv.key?('retrains')

        made = Array(adv['retrains']).reject { |one| one['to'].blank? }.map { |one| "#{retrained_feat(one)} to #{one['to']}" }
        pruned = adv.reject { |key, _value| key == 'retrains' }

        made.empty? ? pruned : pruned.merge('retrains' => made)
      end

      # The feat retrained, with the feats it gave that go with it: "Animal Accomplice (with Pet)".
      def self.retrained_feat(one)
        also = Array(one['also'])

        also.empty? ? one['from'].to_s : "#{one['from']} (with #{also.join(', ')})"
      end

      def self.prune_open_advancement(adv)
        prune_open_class_options(prune_open_slot_lists(prune_open_magic_stats(adv)))
      end

      def self.open_slot_key?(key)
        OPEN_SLOT_KEYS.include?(key.to_s) || key.to_s.start_with?("raise ")
      end

      def self.prune_open_slot_lists(adv)
        adv.each_with_object({}) do |(key, value), pruned|
          next pruned[key] = value unless open_slot_key?(key)

          kept = prune_open_slots(value)
          pruned[key] = kept unless kept.nil?
        end
      end

      def self.prune_open_class_options(adv)
        options = adv[CLASS_OPTION_ADV_KEY]

        return adv unless options.is_a?(Hash)

        chosen = options.select { |_feature, option| option.is_a?(String) }
        pruned = adv.dup

        if chosen.empty?
          pruned.delete(CLASS_OPTION_ADV_KEY)
        else
          pruned[CLASS_OPTION_ADV_KEY] = chosen
        end

        pruned
      end

      def self.prune_open_slots(value)
        if value.is_a?(Array)
          kept = value.reject { |entry| open_slot?(entry) }

          return kept.empty? ? nil : kept
        end

        if value.is_a?(Hash)
          kept = value.each_with_object({}) do |(key, sub), result|
            pruned = prune_open_slots(sub)

            result[key] = pruned unless pruned.nil?
          end

          return kept.empty? ? nil : kept
        end

        open_slot?(value) ? nil : value
      end

      def self.prune_open_magic_stats(adv)
        magic_stats = adv['magic_stats']

        return adv unless magic_stats.is_a?(Hash)

        pruned = if magic_stats['innate_spell'].is_a?(Hash)
          chosen_innate_spell?(magic_stats['innate_spell']) ? magic_stats : drop_innate_spell(magic_stats)
        else
          magic_stats.each_with_object({}) do |(source, stats), result|
            if stats.is_a?(Hash) && stats['innate_spell'].is_a?(Hash) && !chosen_innate_spell?(stats['innate_spell'])
              stats = drop_innate_spell(stats)
            end

            result[source] = stats unless stats.is_a?(Hash) && stats.empty?
          end
        end

        adv = adv.dup

        if pruned.empty?
          adv.delete('magic_stats')
        else
          adv['magic_stats'] = pruned
        end

        adv
      end

      def self.chosen_innate_spell?(info)
        Array(info['name']).any? { |name| !name.to_s.casecmp?('open') }
      end

      def self.drop_innate_spell(stats)
        stats.reject { |key, _| key.to_s == 'innate_spell' }
      end

      def self.open_slot?(value)
        Pf2e.open_skill_token?(value)
      end

      # A list with its open markers counted rather than repeated: "Athletics, 2 open".
      def self.format_open_list(value)
        return value.sort.join(", ") if !value.is_a?(Array) || value.empty?

        counts = { 'open untrained' => 0, 'open lore untrained' => 0, 'open lore' => 0, 'open' => 0 }
        items = []

        value.each do |item|
          token = item.to_s.downcase
          counts.key?(token) ? counts[token] += 1 : items << item
        end

        open_labels = counts.reject { |_label, count| count.zero? }.map { |label, count| "#{count} #{label}" }

        items = items.sort
        return open_labels.join(", ") if items.empty?
        return items.join(", ") if open_labels.empty?

        "#{items.join(", ")}, #{open_labels.join(", ")}"
      end

      def self.format_stat_heading(key)
        label = format_spell_level_heading(key).to_s.downcase.gsub("_", " ")

        STAT_HEADING_LABELS.each do |find, replace|
          label = label.gsub(/\b#{find}\b/, replace)
        end

        label.split.map { |word| word.sub(/\A\(?[a-z]/) { |start| start.upcase } }.join(" ").gsub("Dcs", "DCs")
      end

      def self.format_stat_value(value)
        return format_open_list(value) if value.is_a?(Array)
        return value.titleize if value.is_a?(String)

        value
      end

      RANK_HEADINGS = { '1' => '1st-rank', '2' => '2nd-rank', '3' => '3rd-rank', '4' => '4th-rank', '5' => '5th-rank',
                        '6' => '6th-rank', '7' => '7th-rank', '8' => '8th-rank', '9' => '9th-rank', '10' => '10th-rank' }.freeze

      def self.format_spell_level_heading(key)
        label = key.to_s.strip

        return Pf2emagic.any_rank_heading(label) if Pf2emagic.any_rank?(label)
        return "Cantrip" if label.casecmp?("cantrip") || label == "0"

        RANK_HEADINGS.fetch(label, label)
      end
    end
  end
end
