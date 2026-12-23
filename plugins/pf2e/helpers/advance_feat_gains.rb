module AresMUSH
  module Pf2e

    # What the level's feats give once it's finished, in sentences: "You become trained in Khazad Lore. Additional
    # Lore's 3rd-level increase then makes you an expert." The draft holds each gift under the feat's name, with the
    # choice made for it and the level of a later increase in parentheses: "Additional Lore (Khazad Lore, level 3)".
    # One row gathers a feat's gifts for one choice. `advance/review` and the portal's Level Advancement tab both show
    # these rows.
    module AdvanceFeatGains

      RANKS = %w(untrained trained expert master legendary).freeze

      # The proficiencies a sentence can name, by the draft's key, in the order they're listed.
      PROFICIENCIES = { 'weapon_prof' => :weapons, 'armor_prof' => :armor, 'saves' => :saves }.freeze

      WEAPON_KINDS = %w(simple martial advanced monk).freeze

      WORDS = %w(advance_gain_heading advance_gain_rank advance_gain_rank_then advance_gain_rank_later advance_gain_sneak
                 advance_gain_sneak_then advance_gain_sneak_later advance_gain_thing advance_gain_attack advance_gain_formula
                 advance_gain_plain).map { |key| "pf2e.#{key}" }.freeze

      # The rank a skill reaches when it's raised, or the rank it has when it can't go higher.
      def self.rank_after(char)
        lambda do |skill|
          held = Pf2eSkills.find_skill(skill, char)
          held ? Pf2eSkills.get_next_prof(char, skill) || held.prof_level : 'trained'
        end
      end

      # Each row as [ feat, sentences ].
      def self.rows(advancement, to_assign, rank_after:)
        chosen = (to_assign || {})['feat_choices'] || {}
        ranks = {}
        raise_skill = lambda do |skill|
          ranks[skill] = ranks.key?(skill) ? RANKS.fetch(RANKS.index(ranks[skill]).to_i + 1, RANKS.last) : rank_after.call(skill).to_s
        end
        picks = Array(advancement['raise skill']) + Array(advancement['raise skill choice'])
        picks.map(&:to_s).reject { |skill| Pf2e.open_skill_token?(skill) }.each(&raise_skill)

        gathered(advancement['grants']).map do |(feat, _choice), gifts|
          gifts = gifts.sort_by { |(level, _payload)| level.to_i }
                       .map { |(level, payload)| [ level, gains(payload, Array(chosen[feat]), ranks, raise_skill) ] }

          [ feat, sentences(feat, gifts) ]
        end
      end

      # The draft's gifts as { [ feat, choice ] => [ [ level, payload ] ] }. Formulas are one row whichever was chosen.
      def self.gathered(grants)
        return {} unless grants.is_a?(Hash)

        grants.select { |_key, payload| payload.is_a?(Hash) && payload.any? }.each_with_object({}) do |(key, payload), found|
          feat, choice, level = parse(key)
          choice = nil if payload.keys == [ 'formula' ]
          (found[[ feat, choice ]] ||= []) << [ level, payload ]
        end
      end

      # "Skill Mastery (Rogue) (Stealth, level 12)" as [ "Skill Mastery (Rogue)", "Stealth", 12 ]. A feat's own name
      # can end in parentheses, so the longest name the game has a feat for is the feat.
      def self.parse(key)
        text = key.to_s
        level = nil
        text = text.sub(/(?: \(|, )level (\d+)\)\z/) do |ending|
          level = Regexp.last_match(1).to_i
          ending.start_with?(',') ? ')' : ''
        end

        feats = Global.read_config('pf2e_feats') || {}
        names = [ text ]
        text.scan(/ \(/) { names << Regexp.last_match.pre_match }
        feat = names.select { |name| feats.key?(name) }.max_by(&:length) || (names.size > 1 ? names[1] : text)
        choice = text.delete_prefix(feat).strip.delete_prefix('(').delete_suffix(')')

        [ feat, choice.empty? ? nil : choice, level ]
      end

      # One gift sorted into what a sentence can say: `ranks` as { [ kind, name ] => rank }, the sneak attack dice, the
      # things named, the attacks, and the formulas. Whatever else it holds is `rest`.
      def self.gains(payload, chosen, ranks, raise_skill)
        found = { :ranks => {}, :things => [], :attacks => [], :formulas => [], :rest => {} }

        payload.each do |key, value|
          case key.to_s
          when 'skill'
            names = Array(value).map(&:to_s)
            next found[:rest][key] = value if names.any? { |name| Pf2e.open_skill_token?(name) }

            names.each { |name| found[:ranks][[ :skills, name ]] = ranks[name] = 'trained' }
          when 'raise_skill'
            Array(value).map(&:to_s).each { |name| found[:ranks][[ :skills, name ]] = raise_skill.call(name) }
          when 'combat_stats' then combat(value, chosen, found)
          when 'special' then found[:things] += Array(value).map { |sense| sense.to_s.sub(/\A[A-Z]/, &:downcase) }
          when 'feature' then found[:things] += Pf2e.granted_features(value).map(&:last)
          when 'attack' then found[:attacks] += value.map { |name, info| attack(name, info) }
          when 'formula' then found[:formulas] += value.values.flatten.map(&:to_s)
          else found[:rest][key] = value
          end
        end

        found
      end

      def self.combat(stats, chosen, found)
        rest = {}

        stats.each do |key, value|
          if PROFICIENCIES.key?(key) && value.is_a?(Hash)
            value.each do |name, rank|
              names = name == Pf2e::CHOSEN_LABEL_SENTINEL ? chosen : [ name ]
              names.each { |one| found[:ranks][[ PROFICIENCIES[key], one.to_s ]] = rank.to_s }
            end
          elsif key == 'perception' then found[:ranks][[ :perception, 'Perception' ]] = value.to_s
          elsif key == 'sneak_attack' then found[:sneak] = value.to_s
          else rest[key] = value
          end
        end

        found[:rest].merge!(rest)
      end

      def self.attack(name, info)
        info = info.is_a?(Hash) ? info : {}
        type = IWR::LETTERS.fetch(info['damage_type'].to_s.downcase, info['damage_type'])
        does = [ info['damage'], type ].compact.join(' ')

        does.empty? ? name.to_s : "#{name} (#{does})"
      end

      # A feat's gifts in level order, the ones with no level first. A later increase to something the feat gives now is
      # told as what happens next; any other is told by itself.
      def self.sentences(feat, gifts)
        now, later = gifts.partition { |(level, _found)| level.nil? }
        now = now.map(&:last)
        said = now.flat_map { |found| ranks_now(found[:ranks]) }
        said += now.filter_map { |found| found[:sneak] && t('pf2e.advance_gain_sneak', :dice => found[:sneak]) }

        said += ranks_later(feat, now, later) + sneak_later(feat, now, later)

        all = gifts.map(&:last)
        said += listed('pf2e.advance_gain_thing', all, :things) + listed('pf2e.advance_gain_attack', all, :attacks) +
                listed('pf2e.advance_gain_formula', all, :formulas)

        (said + all.flat_map { |found| plain(found[:rest]) }).join(' ')
      end

      def self.ranks_now(ranks)
        by_rank(ranks).map { |rank, held| t('pf2e.advance_gain_rank', :rank => rank_words(rank), :what => phrase(held)) }
      end

      def self.ranks_later(feat, now, later)
        raising = later.reject { |(_level, found)| found[:ranks].empty? }
        return [] if raising.empty?

        reached = raising.map { |(_level, found)| found[:ranks] }.reduce(:merge)
        words = increases(feat, raising)
        started = now.flat_map { |found| found[:ranks].keys }

        if started.sort == reached.keys.sort && reached.values.uniq.one?
          return [ t('pf2e.advance_gain_rank_then', **words, :rank => rank_words(reached.values.first)) ]
        end

        by_rank(reached).map { |rank, held| t('pf2e.advance_gain_rank_later', **words, :rank => rank_words(rank), :what => phrase(held)) }
      end

      def self.sneak_later(feat, now, later)
        raising = later.select { |(_level, found)| found[:sneak] }
        return [] if raising.empty?

        key = now.any? { |found| found[:sneak] } ? 'pf2e.advance_gain_sneak_then' : 'pf2e.advance_gain_sneak_later'
        [ t(key, **increases(feat, raising), :dice => raising.last.last[:sneak]) ]
      end

      # "3rd- and 7th-level", with how many increases that is.
      def self.increases(feat, raising)
        levels = raising.map(&:first).uniq.map { |level| Lookup.ordinal(level) }

        { :feat => feat, :levels => "#{levels.map.with_index { |one, index| index == levels.size - 1 ? one : "#{one}-" }.to_sentence}-level",
          :count => levels.size }
      end

      def self.by_rank(ranks)
        ranks.keys.group_by { |key| ranks[key] }
      end

      def self.rank_words(rank)
        { 'expert' => 'an expert', 'master' => 'a master' }.fetch(rank, rank)
      end

      # Proficiencies in words: "unarmed attacks and simple, martial, and advanced weapons".
      def self.phrase(held)
        held.group_by(&:first).flat_map { |kind, keys| named(kind, keys.map(&:last)) }.to_sentence
      end

      def self.named(kind, names)
        case kind
        when :weapons
          kinds, others = (names - [ 'unarmed' ]).partition { |name| WEAPON_KINDS.include?(name) }
          [ names.include?('unarmed') ? 'unarmed attacks' : nil, kinds.any? ? "#{kinds.to_sentence} weapons" : nil, *others ].compact
        when :armor
          worn = names - [ 'unarmored' ]
          [ names.include?('unarmored') ? 'unarmored defense' : nil, worn.any? ? "#{worn.to_sentence} armor" : nil ].compact
        when :saves then [ "#{names.map(&:capitalize).to_sentence} saves" ]
        else names
        end
      end

      def self.listed(key, all, kind)
        names = all.flat_map { |found| found[kind] }.uniq
        names.empty? ? [] : [ t(key, :count => names.size, :names => names.to_sentence) ]
      end

      # Something no sentence covers, as its headings and value.
      def self.plain(rest)
        rest.flat_map { |key, value| AdvanceGroups.leaves(AdvanceChosen.node(key, value, 0), []) }
            .map { |(path, text)| t('pf2e.advance_gain_plain', :label => path.join(', '), :value => text) }
      end
    end
  end
end
