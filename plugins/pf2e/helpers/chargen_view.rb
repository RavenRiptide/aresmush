module AresMUSH
  module Pf2e

    # The Pathfinder 2e tab of the portal's chargen page, as plain data: which step of chargen the character
    # is at, what they've chosen in each step they've reached, and every choice still open with the command
    # that makes it. The open choices are `Chargen::Outstanding`'s, so the tab, cg/review, and the submit
    # refusal can't disagree about what's left.
    module ChargenView

      STEPS = [ [ 'info', 'Basic information' ], [ 'attributes', 'Attributes' ], [ 'skills', 'Skills and languages' ],
                [ 'feats', 'Feats and magic' ], [ 'done', 'Done' ] ].freeze

      STEP_KEYS = STEPS.map(&:first).freeze

      # The box on the tab that shows each kind of open choice.
      SECTIONS = {
        'boosts' => 'boosts', 'score_too_high' => 'modifiers', 'skills' => 'skills', 'languages' => 'languages',
        'feats' => 'feats', 'feat_choice' => 'choices', 'divine_font' => 'magic', 'makeshift' => 'magic',
        'innate' => 'magic', 'repertoire' => 'magic', 'spellbook' => 'magic', 'familiar' => 'familiar',
        'companion' => 'companion'
      }.freeze

      BOOST_SOURCES = [ [ 'ancestry', 'Ancestry' ], [ 'background', 'Background' ], [ 'charclass', 'Class' ],
                        [ 'free', 'Free' ] ].freeze

      # The step a character is at. Feats have no commit of their own, so the sheet is done once nothing is
      # left, and until then they're at feats.
      def self.step(baseinfo_locked, checkpoint, finished)
        checkpoint = checkpoint.to_s
        return 'info' if !baseinfo_locked || checkpoint.blank? || checkpoint == 'start'
        return 'attributes' if checkpoint == 'info'
        return 'skills' if checkpoint == 'abilities'

        finished ? 'done' : 'feats'
      end

      def self.step_of(char)
        step(char.pf2_baseinfo_locked, char.pf2_checkpoint, Chargen::Outstanding.none?(char))
      end

      def self.reached?(step, current)
        STEP_KEYS.index(step) <= STEP_KEYS.index(current)
      end

      # Open choices as the tab shows them: `open` by the box each goes in, and `left` for the step the
      # character is at. `left` holds the commit that finishes the step, and any choice an earlier step
      # left open again, such as a skill a feat reopened. `items` carry their rendered `line`.
      def self.sections(items, current)
        open = Hash.new { |hash, key| hash[key] = [] }
        left = []

        items.each do |found|
          box = SECTIONS[found['kind']]
          open[box] << found['line'] if box

          earlier = found['step'] && STEP_KEYS.include?(found['step']) && STEP_KEYS.index(found['step']) < STEP_KEYS.index(current)
          left << found['line'] if found['step'].nil? || earlier
        end

        { open: open.to_h, left: left }
      end

      # Text from the game's screens, with its colour codes taken out.
      def self.plain(text)
        AnsiFormatter.strip_ansi(MushFormatter.format(text.to_s)).strip
      end

      def self.of(char, viewer)
        current = step_of(char)
        items = Chargen::Outstanding.items(char).map do |found|
          { 'kind' => found['kind'], 'step' => found['step'], 'line' => plain(Chargen::Outstanding.line(found, :plain)) }
        end
        reached = ->(name) { reached?(name, current) }
        editable = ChargenWeb.editable?(char, viewer)

        { name: char.name, step: current, staff: ChargenWeb.staff?(char, viewer), editable: editable,
          undo: editable ? undo(char) : nil,
          controls: editable ? ChargenControls.of(char, current) : nil,
          steps: STEPS.map { |key, title| { key: key, title: title, state: step_state(key, current) } },
          info: info(char),
          attributes: reached.call('attributes') ? attributes(char) : nil,
          skills: reached.call('skills') ? skills(char) : nil,
          feats: reached.call('feats') ? feats(char) : nil,
          outstanding: items.map { |found| { kind: found['kind'], step: found['step'], line: found['line'] } },
          notes: notes(char, viewer, current) }.merge(sections(items, current))
      end

      # What Undo and Redo would do now. Undo is refused when something changed the sheet that the journal
      # didn't record, since taking the last step back would take that change with it: `stale_key` says so.
      def self.undo(char, stale_key = 'pf2e.cg_web_undo_stale')
        last = DraftJournal.steps(char).last
        stale = DraftJournal.stale?(char)

        note = if stale
                 t(stale_key)
               elsif last.nil?
                 t('pf2e.cg_web_undo_none')
               elsif last.described
                 t('pf2e.cg_web_undo', :action => last.action)
               else
                 t('pf2e.cg_web_undo_command', :action => last.action)
               end

        { can_undo: !last.nil? && !stale, can_redo: DraftJournal.undone(char).any?, note: note }
      end

      def self.step_state(key, current)
        return 'now' if key == current

        reached?(key, current) ? 'done' : 'later'
      end

      def self.notes(char, viewer, current)
        found = { intro: t('pf2e.cg_web_intro'), not_chosen: t('pf2e.cg_web_not_chosen'), no_skills: t('pf2e.cg_web_no_skills'),
                  no_feats: t('pf2e.cg_web_no_feats') }
        found[:staff] = t('pf2e.cg_web_staff', :name => char.name) if ChargenWeb.staff?(char, viewer)
        found[:locked] = t('chargen.app_in_progress') if !ChargenWeb.staff?(char, viewer) && char.chargen_locked
        found.merge!(boost_choose: t('pf2e.cg_web_boost_choose'), skill_search: t('pf2e.cg_web_skill_search'),
                     language_choose: t('pf2e.cg_web_language_choose'))
        found[:feats_left] = t('pf2e.cg_web_feats_left') if current == 'feats'
        found[:done] = t('pf2e.cg_web_done') if current == 'done'
        found
      end

      # Each basic choice that applies to their class, set or not. A specialty and its option show only for
      # a class that has them, and sanctification only for a class that uses it.
      def self.info(char)
        base = char.pf2_base_info || {}
        faith = char.pf2_faith || {}
        charclass = base['charclass'].to_s
        label = (Global.read_config('pf2e', 'subclass_names') || {})[charclass] || 'Specialty'

        fields = [ [ 'Ancestry', base['ancestry'] ], [ 'Heritage', base['heritage'] ], [ 'Background', base['background'] ],
                   [ 'Class', base['charclass'] ] ]
        fields << [ label, base['specialize'] ] if Pf2e.needs_specialty?(charclass)
        fields << [ "#{label} Option", base['specialize_info'] ] if Pf2e.needs_specialty_choice?(charclass, base['specialize'])
        fields << [ 'Alignment', faith['alignment'] ]
        fields << [ 'Deity', faith['deity'] ]
        fields << [ 'Sanctification', faith['sanctification'] ] if Pf2e.uses_sanctification?(charclass)

        fields.map { |name, value| { label: name, value: value.to_s.presence } }
      end

      # The boosts chosen from each source. A pick still open, or a list of options to choose between, is
      # not yet a boost.
      def self.attributes(char)
        boosts = char.pf2_boosts_working || {}

        chosen = BOOST_SOURCES.filter_map do |source, label|
          next unless boosts.key?(source)

          values = boosts[source].is_a?(Array) ? boosts[source] : [ boosts[source] ]
          picked = values.select { |value| value.is_a?(String) && !value.blank? && !value.casecmp?('open') }

          { source: label, picked: picked.sort }
        end

        { boosts: chosen, modifiers: SheetView.attributes(char).map { |row| { name: row[:name], modifier: row[:modifier] } } }
      end

      def self.skills(char)
        trained = char.skills.to_a.reject { |skill| skill.prof_level.to_s.blank? || skill.prof_level == 'untrained' }

        { skills: ProfileSheet.items(trained.map(&:name).sort, 'skill'),
          languages: ProfileSheet.items(DraftSheet.of(char).languages.uniq.sort, 'language') }
      end

      def self.feats(char)
        { feats: SheetView.feats(char), choices: choices(char), magic: magic(char),
          familiar: familiar(char), companion: companion(char) }
      end

      # Each feat or class choice with something picked for it. What's still open is in the choices box's
      # open lines.
      def self.choices(char)
        rows = PF2CGReviewLockDisplay.choice_rows(Pf2e.pending_feat_choices(char)) { nil }

        rows.reject { |row| row[:picked].empty? }.map { |row| { choice: row[:choice], picked: row[:picked] } }
      end

      def self.magic(char)
        return nil unless AresMUSH.const_defined?('Pf2emagic')

        to_assign = char.pf2_to_assign || {}
        magic = char.magic
        lists = [ [ 'Repertoire', ranked(to_assign['repertoire']) ], [ 'Spellbook', ranked(to_assign['spellbook']) ] ]

        innate = Pf2emagic::Entries.innate_grants(magic).map { |grant| [ grant['level'], grant['name'] ] }
        lists << [ 'Innate Spells', ranked(innate.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }) ]

        font = magic&.divine_font.presence

        { lists: lists.reject { |_name, ranks| ranks.empty? }.map { |name, ranks| { name: name, ranks: ranks } },
          divine_font: font ? Pf2e.pretty_string(font) : nil }
      end

      # { rank => [ spells ] } as rows in rank order, leaving out picks still open. A list kept by class has
      # one more level of nesting.
      def self.ranked(by_rank)
        return [] unless by_rank.is_a?(Hash)

        flat = by_rank.values.all? { |value| value.is_a?(Hash) } ? by_rank.values.reduce({}) { |all, one| all.merge(one) } : by_rank

        flat.filter_map do |rank, spells|
          picked = Array(spells).map(&:to_s).reject { |spell| spell.blank? || spell.casecmp?('open') }
          next if picked.empty?

          { rank: rank_label(rank), order: rank_order(rank), spells: ProfileSheet.items(picked.sort, 'spell') }
        end.sort_by { |row| row[:order] }.map { |row| row.except(:order) }
      end

      def self.rank_order(rank)
        rank.to_s.casecmp?('cantrip') ? 0 : rank.to_i
      end

      def self.rank_label(rank)
        return 'Cantrips' if rank_order(rank).zero?

        "#{Pf2emagic.ordinal_level(rank)} Rank"
      end

      # What cg/review shows of a familiar or a companion: [ label, value ] pairs, then sentences.
      def self.review(title, lines)
        return nil if lines.empty?

        { title: title,
          rows: lines.select { |line| line.is_a?(Array) }.map { |label, value| { label: plain(label), value: plain(value) } },
          lines: lines.reject { |line| line.is_a?(Array) }.map { |line| plain(line) } }
      end

      def self.familiar(char)
        return nil unless Familiar.main_source(char)

        review(Familiar.review_title(char), Familiar.review_lines(char))
      end

      def self.companion(char)
        review('Animal Companion', Companion.review_lines(char))
      end
    end
  end
end
