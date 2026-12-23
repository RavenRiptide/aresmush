module AresMUSH
  module Pf2e

    class PF2AdvanceReviewTemplate < ErbTemplateRenderer
      include CommonTemplateFields

      attr_accessor :char, :client

      def initialize(char, client)
        @char = char
        @client = client

        @to_assign = char.pf2_to_assign

        super File.dirname(__FILE__) + "/advance_review.erb"
      end

      def new_level
        @char.pf2_level + 1
      end

      def section_line(title)
        @client.screen_reader ? title : line_with_text(title)
      end

      def title
        "#{@char.name}: Advancing to Level #{new_level}"
      end

      def has_advancement
        !advancement.empty?
      end

      def advancement
        @advancement_lines ||= build_advancement + companion_advancement
      end

      # What the level does to their animal companion, as one more entry in "Options So Far", laid out
      # as build_advancement lays out a nested hash: the heading, then each row indented under it.
      def companion_advancement
        return [] unless companion_level && !companion_level['rows'].empty?

        rows = companion_level['rows'].map do |(label, value)|
          if value.is_a?(Array)
            inner = value.map { |(sublabel, subvalue)| "%r%b%b%b%b%xh#{sublabel}:%xn #{subvalue}" }.join
            "%r%b%b#{item_color}#{label}:%xn#{inner}"
          else
            "%r%b%b#{item_color}#{label}:%xn #{value}"
          end
        end

        [ "#{item_color}#{companion_level['heading']}:%xn#{rows.join}" ]
      end

      def build_advancement
        AdvanceChosen.of(@char).map { |node| draw_chosen(node, 0) }
      end

      # One node of AdvanceChosen's tree, with the rows under it indented. The two outer levels are in the
      # item colour and the rest highlighted.
      def draw_chosen(node, depth)
        heading = case depth
                  when 0 then "#{item_color}#{node['heading']}:%xn"
                  when 1 then "%r%b%b#{item_color}#{node['heading']}:%xn"
                  else "%r#{'%b' * (2 * depth)}%xh#{node['heading']}:%xn"
                  end

        return "#{heading} #{node['text']}" unless node['rows']

        gap = depth <= 1 && !node['spell'] ? ' ' : ''
        "#{heading}#{gap}#{node['rows'].map { |row| draw_chosen(row, depth + 1) }.join}"
      end

      def has_options
        !options.empty?
      end

      def options
        @option_lines ||= build_options
      end

      # The help topic that covers each open slot, keyed by the to_assign key the review shows it
      # under, with the activity it names.
      #
      # Naming the slot without saying where the commands are leaves a player who cannot guess them
      # unable to finish the level. `cg/review` answers that by pointing at the help topic for the
      # stage rather than printing the grammar inline, and this follows it: one indirection the
      # player already knows how to follow, and a topic with room to explain `<source>` and `<rank>`
      # rather than a 122-character line that wraps badly and is a second copy of the parsers.
      RESOLVED_BY = {
        'open languages' => [ 'learning languages', 'advancelanguages' ],
        'open skills' => [ 'training skills', 'advanceskills' ],
        'raise skill' => [ 'training skills', 'advanceskills' ],
        'raise skill choice' => [ 'training skills', 'advanceskills' ],
        'raise ability' => [ 'raising attributes', 'advanceattributes' ],
        'feats' => [ 'taking feats', 'advancefeats' ],
        'feat choice' => [ 'choosing options', 'advancefeatures' ],
        'class option' => [ 'choosing class features', 'advancefeatures' ],
        'archetype_specialty' => [ 'archetype choices', 'advancearchetypes' ],
        'archetype specialty choice' => [ 'archetype choices', 'advancearchetypes' ],
        'archetype deity' => [ 'archetype choices', 'advancearchetypes' ],
        'archetype key ability' => [ 'archetype choices', 'advancearchetypes' ],
        'archetype_sanctification' => [ 'archetype choices', 'advancearchetypes' ],
        'retrains' => [ 'retraining feats', 'advanceretrain' ],
        'repertoire' => [ 'selecting spells', 'advancespells' ],
        'spellbook' => [ 'selecting spells', 'advancespells' ],
        'innate' => [ 'selecting spells', 'advancespells' ],
        'divine font' => [ 'choosing your divine font', 'advancespells' ]
      }.freeze

      # A formula choice, such as a Formula Book, is held under `feat choice` like any other, but
      # its commands are explained in the formulas topic rather than the options one.
      FORMULA_CHOICE_HELP = [ 'picking formulas', 'advanceformulas' ].freeze

      # `To review advancement commands for taking feats, see 'help advancefeats'.`
      def self.help_for(key)
        found = RESOLVED_BY[key.to_s]

        return nil unless found

        slot_help(found)
      end

      def self.formula_choice_help
        slot_help(FORMULA_CHOICE_HELP)
      end

      def self.slot_help(found)
        t('pf2e.advance_slot_help', :activity => found.first, :topic => found.last)
      end

      # One key at a time, with its help pointer appended after whatever that key rendered.
      #
      # The pointer is added here rather than inside one branch of the renderer, so a slot that goes
      # through another - a feat slot, a spell slot, a skill raise - cannot be missed.
      def build_options
        list = []

        # A retrain the level owes is held in the advancement draft rather than in to_assign, so it is
        # listed first, beside the feat that made it owed.
        retrains = retrain_option_lines
        unless retrains.empty?
          list.concat(retrains)
          list << "%b%b#{self.class.help_for('retrains')}"
        end

        pending_options.each_pair do |key, value|
          # Signature spells are owed per rank of a repertoire rather than as a slot of their own, so
          # they are said in the messages above rather than listed here, and their message carries
          # its own pointer.
          next if key == "signature"

          if key == "feat choice" && value.is_a?(Hash)
            list.concat(feat_choice_lines(value))
            next
          end

          lines = option_lines_for(key, value)

          next if lines.empty?

          list.concat(lines)

          hint = self.class.help_for(key)
          list << "%b%b#{hint}" if hint
        end

        list.reject { |item| item.to_s.strip.empty? }
      end

      # Open feat choices, each group followed by the pointer to its own help topic: formula choices
      # are filled the same way but explained in the formulas topic, so a Formula Book listed under
      # the options pointer would send the player to a page that never mentions it.
      def feat_choice_lines(choices)
        formulas, options = choices.partition { |name, _slots| Pf2e.formula_choice?(choice_block(name)) }

        list = []

        [ [ options, self.class.help_for('feat choice') ],
          [ formulas, self.class.formula_choice_help ] ].each do |group, hint|
          lines = option_lines_for('feat choice', group.to_h)

          next if lines.empty?

          list.concat(lines)
          list << "%b%b#{hint}"
        end

        list
      end

      def choice_block(name)
        Pf2e.find_choice_block(@char, name)
      end

      # The lines one outstanding key renders as. A `return` here is what a `next` was when this
      # was the body of the loop above: done with this key.
      def option_lines_for(key, value)
        list = []

        if key == "grants" && value.is_a?(Hash)
            value.each_pair do |feat, grant_info|
              list << "#{item_color}#{feat}:%xn #{grant_info}"
            end

            return list
          end

          # Outstanding feat choices, shown by what they are for rather than by listing
          # every option, which can run to hundreds. advance/info has the full list.
          if key == "feat choice" && value.is_a?(Hash)
            value.each_pair do |name, slots|
              next unless Array(slots).include?('open')

              block = choice_block(name)
              summary = block ? Pf2e.choice_summary(block) : 'eligible option'

              list << "#{item_color}#{name}:%xn #{summary}"
            end

            return list
          end

          # Process according to the data type of the key.
          heading = key.gsub("charclass", "class feat")
                       .gsub(/(?<!raise )skill/, "skill feat(s)")
                       .gsub("raise ability", "raise attributes")
                       .gsub("key ability", "key attribute")
                       .split(/[_\s]+/)
                       .map {|word| word.capitalize}
                       .join(" ")

          if value.is_a? Array
            formatted = if key == "archetype key ability"
              format_or_list(value)
            else
              format_open_list(value)
            end

            list << "#{item_color}#{heading}:%xn #{formatted}" unless value.empty?
          elsif value.is_a? Hash
            if key == "class option" || key == "charclass option"
              list << "#{item_color}Class Feature Option:%xn"

              value.each_pair do |subkey, subvalue|
                option_list = if subvalue.is_a?(Hash)
                  subvalue.keys
                else
                  Array(subvalue).map { |opt| opt.is_a?(Array) ? opt.first : opt }
                end
                list << "%b%b#{item_color}#{subkey}:%xn #{option_list.sort.join(", ")}" unless option_list.empty?
              end

              return list
            end

            if key == "innate"
              innate_lines = innate_option_lines(value)

              unless innate_lines.empty?
                list.concat(innate_lines)

                return list
              end
            end

            if rank_keyed_spell_list?(key, value)
              spell_lines = spell_option_lines(value, key)

              unless spell_lines.empty?
                list << "#{item_color}#{heading} Spells:%xn #{spell_lines.join}"

                return list
              end
            end

            sublist = []
            value.each_pair do |subkey, subvalue|
              subheading = subkey.to_s
                .gsub("charclass", "class feat(s)")
                .gsub(/(?<!raise )skill/, "skill feat(s)")
                .split
                .map {|word| word.capitalize}
                .join(" ")
              if subvalue.is_a? Array
                display_subheading = subheading

                if key == "feats"
                  display_subheading = format_feat_type_heading(subkey)
                elsif ["repertoire", "spellbook", "innate"].include?(key)
                  level_heading = format_spell_level_heading(subkey)
                  display_subheading = level_heading.casecmp?("cantrip") ? "Cantrip" : "#{level_heading} spell"
                end

                sublist << "#{item_color}#{display_subheading}:%xn #{format_open_list(subvalue)}"
              elsif subvalue.is_a? Hash
                subsublist = []
                subvalue.each_pair do |subsubkey, subsubvalue|
                  subsubheading = format_spell_level_heading(subsubkey)
                    .to_s
                    .gsub("_", " ")
                    .split
                    .map {|word| word.capitalize}
                    .join(" ")
                  formatted = subsubvalue.is_a?(Array) ? format_open_list(subsubvalue) : subsubvalue
                  subsublist << "%r%b%b%xh#{subsubheading}:%xn #{formatted}"
                end

                sublist << "#{item_color}#{subheading}:%xn #{subsublist.join}"
              else
                sublist << "#{item_color}#{subheading}:%xn #{subvalue}"
              end
            end

            list << sublist.join("%r")
        else
          list << "#{item_color}#{heading}:%xn #{value}"
        end

        list
      end

      def pending_options
        @pending_options ||= @to_assign.each_with_object({}) do |(key, value), result|
          pending = pending_option(key, value)

          result[key] = pending unless pending.nil?
        end
      end

      CHOICE_FROM_LIST_KEYS = [ 'raise skill choice', 'archetype key ability' ]

      UNRESOLVED_UNTIL_CLEARED_KEYS = [ 'grants', 'feat choice' ]

      def pending_option(key, value)
        return value if UNRESOLVED_UNTIL_CLEARED_KEYS.include?(key.to_s)

        case key.to_s
        when 'archetype'
          # Assigned along with the dedication feat rather than picked, so it is never an option.
          nil
        when *CHOICE_FROM_LIST_KEYS
          value.is_a?(Array) && !value.empty? ? value : nil
        when 'class option', 'charclass option'
          return value unless value.is_a?(Hash)

          pending = value.reject { |_feature, option| option.is_a?(String) }

          pending.empty? ? nil : pending
        when 'archetype specialty choice'
          return value unless value.is_a?(Hash)

          pending = value.select do |_archetype, entry|
            entry.is_a?(Hash) && open_slot?(entry['choice'])
          end

          pending.empty? ? nil : pending
        else
          keep_open_slots(value)
        end
      end

      # Retrains the level owes (`advance/retrain`), each still waiting for its replacement.
      def retrain_option_lines
        Array((@char.pf2_advancement || {})['retrains']).select { |one| one['to'].blank? }.map do |one|
          "#{item_color}Retrain:%xn #{retrained_feat(one)} (a level #{one['level']} #{one['bucket'].to_s.gsub('charclass', 'class')} feat)"
        end
      end

      # A retrain made, as AdvanceChosen shows it.
      def annotate_retrains(adv)
        AdvanceChosen.annotate_retrains(adv)
      end

      def retrained_feat(one)
        AdvanceChosen.retrained_feat(one)
      end

      # What this level does to their animal companion (Companion::Preview.for), or nil when it only
      # raises its level. The choices it waits on are listed with the other options, as any feat choice is.
      def companion_level
        return @companion_level if defined?(@companion_level)

        @companion_level = Pf2e::Companion::Preview.for(@char)
      end

      # A familiar or pet this level gave them, or a witch familiar taking over one: its details, which
      # must be set before the level is done. One staff already approved needs nothing here.
      def show_familiar
        Familiar.awaiting_approval?(@char)
      end

      def familiar_title
        Familiar.review_title(@char)
      end

      def familiar
        Familiar.review_lines(@char).map do |line|
          line.is_a?(Array) ? "#{item_color}#{line[0]}%xn: #{line[1]}" : line
        end
      end

      # What's still to do, or that everything is, then any companion notes. The notes come after,
      # because they don't hold up the level.
      def messages
        msg = Pf2e.advancement_messages(@char) || [ t('pf2e.advance_no_messages') ]
        notes = companion_level ? companion_level['notes'] : []

        (msg + notes).join("%r")
      end

      def help_instructions
        advance_help = t('pf2e.advance_help')
        advance_review_help = t('pf2e.advance_review_help')
        return "#{advance_help}%r#{advance_review_help}"
      end

      def format_open_list(value)
        AdvanceChosen.format_open_list(value)
      end

      def format_feat_type_heading(key)
        label = key.to_s.gsub("charclass", "class").gsub("_", " ").strip
        label = "#{label} feat" unless label.downcase.end_with?("feat")

        label.split.map { |word| word.capitalize }.join(" ")
      end

      def open_slot?(value)
        AdvanceChosen.open_slot?(value)
      end

      def open_slot_count(value)
        return value.values.sum { |sub| open_slot_count(sub) } if value.is_a?(Hash)
        return value.count { |entry| open_slot?(entry) } if value.is_a?(Array)

        open_slot?(value) ? 1 : 0
      end

      def keep_open_slots(value)
        if value.is_a?(Array)
          kept = value.select { |entry| open_slot?(entry) }

          return kept.empty? ? nil : kept
        end

        if value.is_a?(Hash)
          kept = value.each_with_object({}) do |(key, sub), result|
            pending = keep_open_slots(sub)

            result[key] = pending unless pending.nil?
          end

          return kept.empty? ? nil : kept
        end

        open_slot?(value) ? value : nil
      end

      def pending_innate_spell(source)
        magic_stats = @char.pf2_advancement['magic_stats']

        return nil unless magic_stats.is_a?(Hash)
        return magic_stats['innate_spell'] if magic_stats['innate_spell'].is_a?(Hash)

        entry = magic_stats.keys.find { |k| k.to_s.casecmp?(source.to_s) }
        stats = entry ? magic_stats[entry] : nil

        stats.is_a?(Hash) ? stats['innate_spell'] : nil
      end

      def innate_option_lines(value)
        return [] unless value.is_a?(Hash)

        return [] if value.keys.any? { |k| Pf2e.level_key?(k) }

        lines = []

        value.each_pair do |source, slots|
          pending = pending_innate_spell(source)

          return [] unless pending

          open_count = open_slot_count(slots)
          next if open_count.zero?

          lines << "#{item_color}#{source}:%xn%r%b%b%xhInnate Spell(s):%xn #{open_count} open#{innate_spell_detail_lines(pending, 4)}"
        end

        lines
      end

      SPELL_LIST_KEYS = %w(repertoire spellbook innate)

      def rank_keyed_spell_list?(key, value)
        return false unless SPELL_LIST_KEYS.include?(key.to_s)
        return false unless value.is_a?(Hash) && !value.empty?

        value.keys.all? { |level| Pf2e.level_key?(level) }
      end

      def spell_option_lines(value, key = nil)
        restrictions = key.to_s == 'spellbook' ? spellbook_pick_restrictions : {}

        value.filter_map do |level, slots|
          next unless slots.is_a?(Array) && !slots.empty?

          heading = format_spell_level_heading(level)
          restriction = restrictions[level.to_s]
          heading = "#{heading} #{restriction} spells" if restriction

          "%r%b%b#{item_color}#{heading}:%xn #{format_open_list(slots)}"
        end
      end

      def spellbook_pick_restrictions
        @spellbook_pick_restrictions ||= begin
          charclass = @char.pf2_base_info['charclass']
          for_class = Pf2emagic.advancement_restricted_spellbook(@char, charclass)

          map = {}
          for_class.each_pair do |restriction, by_rank|
            next unless by_rank.is_a?(Hash)

            by_rank.each_pair do |rank, count|
              map[rank.to_s] = restriction.to_s if count.to_i.positive?
            end
          end
          map
        end
      end

      def format_or_list(value)
        list = Array(value).compact.map { |entry| entry.to_s.strip }.reject(&:empty?)
        return "" if list.empty?
        return list.first if list.size == 1

        "#{list[0..-2].join(", ")} or #{list[-1]}"
      end

      # What the slot is, which describes an open slot and a filled one alike.
      def innate_spell_detail_lines(info, indent)
        AdvanceChosen.innate_detail_rows(info).map { |row| "%r#{'%b' * indent}%xh#{row['heading']}:%xn #{row['text']}" }.join
      end

      def format_spell_level_heading(key)
        AdvanceChosen.format_spell_level_heading(key)
      end
    end
  end
end
