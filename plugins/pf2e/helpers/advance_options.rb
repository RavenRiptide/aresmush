module AresMUSH
  module Pf2e

    # One list of candidates for an open pick on the Level Advancement tab, filtered and paged as chargen's are
    # (`ChargenOptions`), at the level being gained: a feat slot's (`feat:<type>`), a feat's or class feature's
    # choice (`choice:<name>`), the feats a retrain takes (`retrain`), the spells a spell pick takes
    # (`spell:<list>:<source>:<rank>`, with `any` for a slot of any rank), or the spells a swap could bring in for
    # the spell named in `replace` (`swap:<rank>`). A list answers only while its pick is open.
    #
    # A class feat can be spent three ways, so its list comes in groups: the class's own feats (`class`), each
    # archetype the character has a dedication for (`archetype:<name>`), and dedications (`dedication`). While the
    # character can't start another archetype, the dedications are all listed, none available, under one note.
    module AdvanceOptions

      WORDS = %w(pf2e.advance_web_dedication_none pf2e.advance_web_dedication_one pf2e.advance_web_feats_none
                 pf2e.advance_web_feat_reopens).freeze

      # The chargen tab's row words that read differently here.
      ROW_WORDS = { :reopens => 'pf2e.advance_web_feat_reopens' }.freeze

      # `{ element:, rows:, page:, more:, total:, empty: }`, and for a class feat `group`, `groups`, and `note`; or
      # an Err for a list that isn't open.
      def self.of(char, args)
        element = args['element'].to_s
        kind, name = element.split(':', 2)
        filter = args['filter'].to_s
        all = args['all'].to_s == 'true'

        found = case kind
                when 'feat' then feat_list(char, name.to_s, filter, all, args['group'].to_s)
                when 'choice' then choice_list(char, name.to_s, filter)
                when 'retrain' then retrain_list(char, filter)
                when 'spell' then spell_list(char, name.to_s, args['replace'].to_s, filter)
                when 'swap' then swap_list(char, name.to_s, args['replace'].to_s, filter)
                end

        return Err.new(:no_such_list, 'pf2e.cg_web_no_such_list') unless char.advancing && found

        ChargenOptions.page_of(element, found.delete(:rows), args['page']).merge(empty: t('pf2e.advance_web_feats_none'), **found)
      end

      def self.feat_list(char, type, filter, all, group)
        slots = ((char.pf2_to_assign || {})['feats'] || {})[type]
        return nil unless Advancement::Outstanding.open_marker?(slots)
        return { rows: ChargenOptions.feat_rows(char, type, filter, all, :words => ROW_WORDS) } unless type == 'charclass'

        groups = class_feat_groups(char)
        group = 'class' if group.empty?
        return nil unless groups.any? { |one| one[:key] == group }

        dedications = group == 'dedication'
        rows = ChargenOptions.feat_rows(char, type, filter, all || dedications, :words => ROW_WORDS, :unsaid => %w(dedication),
                                        :only => lambda { |_name, details| in_group?(char, group, details) })

        { rows: rows, group: group, groups: groups, note: dedications ? dedications_note(char) : nil }
      end

      def self.class_feat_groups(char)
        charclass = (char.pf2_base_info || {})['charclass']
        archetypes = Pf2e.started_archetypes(char).map { |name| { key: "archetype:#{name}", label: "#{name} Feats" } }

        [ { key: 'class', label: "#{charclass} Feats" }, *archetypes, { key: 'dedication', label: 'Dedications' } ]
      end

      # Whether a class feat belongs in the group. A dedication to the character's own class belongs in none.
      def self.in_group?(char, group, details)
        dedication = Advancement::FeatGain.dedication?(details)
        return dedication && Pf2e.dedication_allowed?(char, details, true) if group == 'dedication'
        return false if dedication

        archetypes = Array(details['assoc_archetype']).compact
        return archetypes.empty? if group == 'class'

        archetypes.any? { |name| group == "archetype:#{name}" }
      end

      # Why no dedication can be selected, naming each archetype with fewer than two feats and the one it has; nil
      # when the character can start another archetype.
      def self.dedications_note(char)
        short = Pf2e.short_archetypes(char)
        return nil if short.empty?

        short.map do |one|
          words = { :archetype => one['archetype'], :dedication => one['dedication'] }

          one['feats'].empty? ? t('pf2e.advance_web_dedication_none', **words) : t('pf2e.advance_web_dedication_one', :feat => one['feats'].first, **words)
        end.join(' ')
      end

      def self.choice_list(char, name, filter)
        rows = ChargenOptions.choice_rows(char, name, filter)

        rows && { rows: rows }
      end

      # Each spell the pick takes, at its rank, or in place of the spell named in `replace`, which the level chose. A
      # list names its source, so one named for a source the pick doesn't come from isn't open.
      def self.spell_list(char, name, replace, filter)
        type, source, rank = name.split(':', 3)
        return nil if [ type, source, rank ].any?(&:blank?)

        args = { 'type' => type, 'class' => source, 'rank' => rank, 'old' => replace.presence }.compact
        judged = AdvanceSpellPicks.judge(char, args.merge('rank' => rank.casecmp?('any') ? '1' : rank))
        return nil if judged.err? || !judged.state['for_class'].to_s.casecmp?(source)

        found = AdvanceSpellPicks.candidates(char, args, filter)
        found.is_a?(Err) ? nil : { rows: found.map { |row| spell_row(row['name'], row['rank']) } }
      end

      def self.swap_list(char, rank, replace, filter)
        return nil if replace.blank? || (char.pf2_advancement || {})['repertoire_swap']

        found = AdvanceSpellPicks.swap_candidates(char, rank, replace, filter)
        found.is_a?(Err) ? nil : { rows: found.map { |name| spell_row(name, AdvanceSpellPicks.rank_of(rank)) } }
      end

      def self.spell_row(name, rank)
        { name: name, key: "spell:#{name}", available: true, reason: nil, rank: rank }
      end

      def self.retrain_list(char, filter)
        owed = Retrain.owed(char)
        return nil unless owed && !Retrain.dependents_block(char, owed)

        feats = Global.read_config('pf2e_feats') || {}
        names = Retrain.options(char, owed).select { |name| ChargenOptions.matches?(filter, name, (feats[name] || {})['traits']) }

        { rows: names.map { |name| { name: name, key: "feat:#{name}", available: true, reason: nil } } }
      end
    end
  end
end
