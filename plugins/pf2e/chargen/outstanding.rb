module AresMUSH
  module Pf2e
    module Chargen

      # What a character in chargen still has to do before their sheet is finished.
      #
      # The one answer to that question. cg/review's messages, the commit gates (through
      # `skills_messages`, `feat_messages`, and the rest), `Pf2e.sheet_complete?`, the `app` screen,
      # and the submit refusal all read it, so none of them can say the sheet is finished while
      # another says it isn't. Every row blocks submitting.
      #
      # Each row in ROWS is one kind of open pick:
      #
      #   kind  - what to call it, for callers that want only some kinds
      #   step  - the chargen step that finishes it, as a player types it after `commit`
      #   items - the open picks, as { key, args, command } hashes
      #
      # An item's `command` is the command that finishes it, given to its message as %{command}
      # (and %{command2} where there are two). `line` renders it for where it's shown: cyan on a
      # screen, white inside a red failure, or plain for the web.
      module Outstanding

        OPEN = 'open'.freeze

        # The boost categories in the order cg/review lists them. Any other category follows.
        BOOST_ORDER = %w{ancestry background charclass free}.freeze

        FEAT_TYPES = [ [ 'charclass', 'class' ], [ 'general', 'general' ], [ 'ancestry', 'ancestry' ],
                       [ 'skill', 'skill' ] ].freeze

        SKILL_CHOICES = [
          [ 'bg skill choice', 'cg_todo_bg_skill', 'bgchoice' ],
          [ 'class skill choice', 'cg_todo_class_skills', 'classchoice' ],
          [ 'specialty skill choice', 'cg_todo_specialty_skill', 'specialtychoice' ]
        ].freeze

        def self.item(key, command, args = {})
          { 'key' => "pf2e.#{key}", 'args' => args, 'command' => command }
        end

        def self.open?(value)
          Array(value).any? { |entry| entry.to_s.casecmp?(OPEN) }
        end

        def self.magic?
          AresMUSH.const_defined?('Pf2emagic')
        end

        # The step a character is standing at, and the commit that moves them on. Last in ROWS, so the
        # picks of a step read before the line saying to lock it in.
        def self.stage_items(char)
          checkpoint = char.pf2_checkpoint.to_s

          if !char.pf2_baseinfo_locked || checkpoint.blank? || checkpoint == 'start'
            return [ item('cg_todo_commit_info', 'commit info') ]
          end

          return [ item('cg_todo_commit_attributes', 'commit attributes') ] if checkpoint == 'info'
          return [ item('cg_todo_commit_skills', 'commit skills') ] if checkpoint == 'abilities'

          # A feat that granted a skill they already had reopened their skills.
          return [ item('cg_todo_commit_featskills', 'commit featskills') ] if !char.pf2_skills_locked

          []
        end

        def self.boost_items(char)
          boosts = char.pf2_boosts_working || {}
          ordered = BOOST_ORDER.select { |category| boosts.key?(category) } + (boosts.keys - BOOST_ORDER)

          ordered.map do |category|
            values = boosts[category].is_a?(Array) ? boosts[category] : [ boosts[category] ]
            next nil unless open?(values) || values.any? { |value| value.is_a?(Array) }

            if category == 'charclass'
              options = values.flatten.reject { |value| value.to_s.casecmp?(OPEN) }.map(&:to_s).uniq.sort
              item('cg_todo_key_attribute', 'boost/set charclass=<attribute>', 'options' => options.to_sentence(:last_word_connector => ', or ', :two_words_connector => ' or '))
            else
              item('cg_todo_boosts', "boost/set #{category}=<attribute>", 'category' => category)
            end
          end.compact
        end

        # A score above 18 is a +4 modifier, the most an attribute can start at.
        def self.score_items(char)
          char.abilities.to_a.select { |ability| ability.base_val.to_i > 18 }.sort_by(&:name).map do |ability|
            item('cg_todo_score_too_high', 'cg/undo', 'score' => ability.name)
          end
        end

        def self.skill_items(char)
          to_assign = char.pf2_to_assign || {}
          items = []

          items << item('cg_todo_free_skills', 'skill/set free=<skill>') if open?(to_assign['open skills'])

          SKILL_CHOICES.each do |(key, locale_key, input)|
            choice = to_assign[key]
            next unless choice.is_a?(Hash) && choice['selected'] == OPEN

            items << item(locale_key, "skill/set #{input}=<skill>")
          end

          items
        end

        def self.language_items(char)
          open?((char.pf2_to_assign || {})['open languages']) ? [ item('cg_todo_languages', 'lang/set <language>') ] : []
        end

        def self.feat_items(char)
          slots = (char.pf2_to_assign || {})['feats'] || {}

          FEAT_TYPES.select { |(type, _word)| open?(slots[type]) }.map do |(type, word)|
            item('cg_todo_feat', "cg/feat #{type}=<feat>", 'type' => word)
          end
        end

        def self.feat_choice_items(char)
          Pf2e.pending_feat_choices(char).select { |_name, slots| open?(slots) }.map do |name, _slots|
            item('cg_todo_feat_choice', "cg/option #{name}=<option>", 'choice' => name)
          end
        end

        def self.divine_font_items(char)
          return [] unless magic?

          fonts = (char.pf2_to_assign || {})['divine font']
          return [] unless fonts.is_a?(Array)

          options = fonts.map { |font| Pf2e.pretty_string(font.to_s) }.to_sentence(:two_words_connector => ' or ', :last_word_connector => ', or ')

          [ item('cg_todo_divine_font', 'cg/font <font>', 'options' => options) ]
        end

        def self.makeshift_items(char)
          return [] unless magic? && Pf2e::Staves.makeshift_open?(char.pf2_to_assign)

          [ item('cg_todo_makeshift', 'addspell makeshift/cantrip = <spell>').tap do |found|
            found['command2'] = 'addspell makeshift/1 = <spell>'
          end ]
        end

        def self.innate_items(char)
          return [] unless magic? && char.magic

          slots = Pf2emagic.innate_slots(Pf2emagic::Entries.pending_innate(char.magic))
          slots ? [ item('cg_todo_innate', nil, 'slots' => slots) ] : []
        end

        # A repertoire or spellbook with a rank still open: a hash of ranks, each a list of picks.
        def self.spell_list_items(char, list)
          return [] unless magic?

          spells = (char.pf2_to_assign || {})[list]
          return [] unless spells.is_a?(Hash) && spells.each_value.any? { |slots| open?(slots) }

          charclass = ((char.pf2_base_info || {})['charclass'] || '<class>').to_s.downcase

          [ item("cg_todo_#{list}", "addspell #{charclass}/<rank> = <spell>") ]
        end

        def self.familiar_items(char)
          missing = Pf2e::Familiar.unfinished(char)
          return [] if missing.empty?

          pet = Pf2e::Familiar::Choices.plain_pet?(char)
          named = missing.map { |key| t("pf2e.familiar_field_#{key}") }.to_sentence

          [ item(pet ? 'cg_todo_pet' : 'cg_todo_familiar', 'help chargen_familiar', 'missing' => named) ]
        end

        def self.companion_items(char)
          Pf2e::Companion.unfinished_name?(char) ? [ item('cg_todo_companion', 'companion/name <name>') ] : []
        end

        ROWS = [
          { 'kind' => 'boosts',         'step' => 'attributes', 'items' => lambda { |char| Outstanding.boost_items(char) } },
          { 'kind' => 'score_too_high', 'step' => 'attributes', 'items' => lambda { |char| Outstanding.score_items(char) } },
          { 'kind' => 'skills',         'step' => 'skills',     'items' => lambda { |char| Outstanding.skill_items(char) } },
          { 'kind' => 'languages',      'step' => 'skills',     'items' => lambda { |char| Outstanding.language_items(char) } },
          { 'kind' => 'feats',          'step' => 'feats',      'items' => lambda { |char| Outstanding.feat_items(char) } },
          { 'kind' => 'feat_choice',    'step' => 'feats',      'items' => lambda { |char| Outstanding.feat_choice_items(char) } },
          { 'kind' => 'divine_font',    'step' => 'feats',      'items' => lambda { |char| Outstanding.divine_font_items(char) } },
          { 'kind' => 'makeshift',      'step' => 'feats',      'items' => lambda { |char| Outstanding.makeshift_items(char) } },
          { 'kind' => 'innate',         'step' => 'feats',      'items' => lambda { |char| Outstanding.innate_items(char) } },
          { 'kind' => 'repertoire',     'step' => 'feats',      'items' => lambda { |char| Outstanding.spell_list_items(char, 'repertoire') } },
          { 'kind' => 'spellbook',      'step' => 'feats',      'items' => lambda { |char| Outstanding.spell_list_items(char, 'spellbook') } },
          { 'kind' => 'familiar',       'step' => 'feats',      'items' => lambda { |char| Outstanding.familiar_items(char) } },
          { 'kind' => 'companion',      'step' => 'feats',      'items' => lambda { |char| Outstanding.companion_items(char) } },
          { 'kind' => 'stage',          'step' => nil,          'items' => lambda { |char| Outstanding.stage_items(char) } }
        ].freeze

        KINDS = ROWS.map { |row| row['kind'] }.freeze

        MAGIC_KINDS = %w{divine_font makeshift innate repertoire spellbook}.freeze

        # Every open pick, in ROWS order, each carrying its row's kind and step. With `kinds`, only those.
        def self.items(char, kinds: nil)
          rows = kinds ? ROWS.select { |row| kinds.include?(row['kind']) } : ROWS

          rows.flat_map do |row|
            row['items'].call(char).map { |found| found.merge('kind' => row['kind'], 'step' => row['step']) }
          end
        end

        def self.none?(char)
          items(char).empty?
        end

        # How a command is shown: cyan on a screen, white in a red failure message, and plain on the web.
        COMMAND_STYLES = {
          :screen => lambda { |command| "'%xc#{command}%xn'" },
          :failure => lambda { |command| "'%xw#{command}%xn%xr'" },
          :plain => lambda { |command| "'#{command}'" }
        }.freeze

        def self.line(found, style = :screen)
          styled = COMMAND_STYLES.fetch(style)
          args = found['args'].dup
          args['command'] = styled.call(found['command']) if found['command']
          args['command2'] = styled.call(found['command2']) if found['command2']

          t(found['key'], **args.transform_keys(&:to_sym))
        end

        def self.lines(char, style = :screen, kinds: nil)
          items(char, kinds: kinds).map { |found| line(found, style) }
        end
      end
    end
  end
end
