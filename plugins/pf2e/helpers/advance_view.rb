module AresMUSH
  module Pf2e

    # The portal's Level Advancement tab, as plain data. A character who may start a level is `ready`, one who
    # can't yet is `blocked` with the reason, and one in the middle of a level is `advancing`, with what's been
    # settled so far (AdvanceGroups) and what's left (Advancement::Outstanding). Both read the same draft as
    # `advance/review`, so the tab and the review can't disagree, though the tab words them as chargen's tab does.
    module AdvanceView

      # Reasons a level can't start that the tab words for itself, by the key `can_start` answers. Any other
      # reason is given in the game's own words.
      REASONS = {
        'pf2e.already_in_encounter' => 'pf2e.advance_web_blocked_encounter',
        'pf2e.familiar_blocks_advance' => 'pf2e.advance_web_blocked_familiar',
        'pf2e.not_enough_xp' => 'pf2e.advance_web_blocked_xp',
        'pf2e.already_max_level' => 'pf2e.advance_web_blocked_max'
      }.freeze

      # A feat slot's type, as the tab names it.
      FEAT_TYPES = { 'charclass' => 'class', 'dedication' => 'archetype' }.freeze

      # Each line the game gives for what's left, and the tab's line in its place, worded as chargen's tab words
      # its open choices: [ key, args ] from the game's args. A line answering nil is given in the game's own
      # words.
      WEB_WORDING = {
        'pf2e.adv_item_feat' => lambda { |args|
          [ 'pf2e.advance_web_todo_feat', { 'type' => AdvanceView.feat_type(args['value']) } ]
        },
        'pf2e.adv_item_raise' => lambda { |args| args['item'].to_s == 'skill' ? [ 'pf2e.advance_web_todo_raise_skill', {} ] : nil },
        'pf2e.adv_item_skill_choice' => lambda { |_args| [ 'pf2e.advance_web_todo_raise_skill', {} ] },
        'pf2e.adv_item_raise_untrained_skill' => lambda { |_args| [ 'pf2e.advance_web_todo_untrained_skill', {} ] },
        'pf2e.adv_item_raise_untrained_skill_multiple' => lambda { |args|
          [ 'pf2e.advance_web_todo_untrained_skills', { 'count' => args['count'] } ]
        },
        'pf2e.adv_item_raise_ability' => lambda { |_args| [ 'pf2e.advance_web_todo_boosts', {} ] },
        'pf2e.adv_item_language' => lambda { |_args| [ 'pf2e.advance_web_todo_languages', {} ] },
        'pf2e.adv_item_class_option_select' => lambda { |args| [ 'pf2e.advance_web_todo_class_option', { 'name' => args['name'] } ] },
        'pf2e.adv_item_feat_choice_pending' => lambda { |args| [ 'pf2e.advance_web_todo_feat_choice', { 'choice' => args['choice'] } ] },
        'pf2e.adv_item_retrain' => lambda { |args|
          [ 'pf2e.advance_web_todo_retrain',
            { 'feat' => args['feat'], 'level' => AdvanceView.level_word(args['level']), 'type' => AdvanceView.feat_type(args['type']) } ]
        },
        'pf2e.adv_item_spells' => lambda { |args| [ 'pf2e.advance_web_todo_spells', { 'options' => args['options'] } ] },
        'pf2e.adv_item_archetype_spellbook' => lambda { |args|
          [ 'pf2e.advance_web_todo_archetype_spellbook', { 'archetype' => args['archetype'] } ]
        },
        'pf2e.adv_item_archetype_repertoire' => lambda { |args|
          [ 'pf2e.advance_web_todo_archetype_repertoire', { 'archetype' => args['archetype'] } ]
        },
        'pf2e.adv_item_innate_spells' => lambda { |_args| [ 'pf2e.advance_web_todo_innate', {} ] },
        'pf2e.adv_item_signaturespells' => lambda { |_args| [ 'pf2e.advance_web_left_signature', {} ] },
        'pf2e.adv_item_archetype_specialty' => lambda { |_args| [ 'pf2e.advance_web_todo_archetype_specialty', {} ] },
        'pf2e.adv_item_archetype_specialty_choice' => lambda { |_args| [ 'pf2e.advance_web_todo_archetype_specialty_choice', {} ] },
        'pf2e.adv_item_archetype_key_ability' => lambda { |_args| [ 'pf2e.advance_web_todo_archetype_key_attribute', {} ] },
        'pf2e.adv_item_archetype_deity' => lambda { |_args| [ 'pf2e.advance_web_todo_archetype_deity', {} ] },
        'pf2e.adv_item_archetype_sanctification' => lambda { |_args| [ 'pf2e.advance_web_todo_archetype_sanctification', {} ] },
        'pf2e.adv_item_grants' => lambda { |args| [ 'pf2e.advance_web_todo_grants', { 'feat' => args['feat'] } ] },
        'pf2e.familiar_review_setup' => lambda { |_args| [ 'pf2e.advance_web_todo_familiar', {} ] },
        'pf2e.familiar_review_setup_pet' => lambda { |_args| [ 'pf2e.advance_web_todo_pet', {} ] }
      }.freeze

      # Every key the tab's own what's-left lines use.
      WEB_TODO_KEYS = %w(feat raise_skill untrained_skill untrained_skills boosts languages class_option feat_choice retrain
                         spells archetype_spellbook archetype_repertoire innate archetype_specialty archetype_specialty_choice
                         archetype_key_attribute archetype_deity archetype_sanctification grants familiar pet)
                        .map { |name| "pf2e.advance_web_todo_#{name}" }.push('pf2e.advance_web_left_signature').freeze

      # The words the tab's controls for the whole level use.
      WRITE_WORDS = %w(pf2e.advance_web_start pf2e.advance_web_finish_wait pf2e.advance_web_finish_ready pf2e.advance_web_finish_question
                       pf2e.advance_web_finish_warning pf2e.advance_web_finish_confirm pf2e.advance_web_finish_cancel
                       pf2e.advance_web_reset_question pf2e.advance_web_reset_warning pf2e.advance_web_reset_confirm
                       pf2e.advance_web_reset_cancel).freeze

      # The words around a pick's list, which chargen's tab uses too.
      PICKER_WORDS = { :search => 'pf2e.cg_web_feat_search', :show_all => 'pf2e.cg_web_feat_show_all',
                       :card_hint => 'pf2e.cg_web_feat_card_hint', :none_match => 'pf2e.cg_web_feats_none_match',
                       :choice_search => 'pf2e.cg_web_choice_search', :skill_search => 'pf2e.cg_web_skill_search',
                       :language_choose => 'pf2e.cg_web_language_choose', :not_chosen => 'pf2e.cg_web_not_chosen' }.freeze

      # The words around a spell list, which chargen's tab uses too.
      SPELL_WORDS = { :search => 'pf2e.cg_web_spell_search', :none_match => 'pf2e.cg_web_spells_none_match',
                      :card_hint => 'pf2e.cg_web_spell_card_hint', :no_spells => 'pf2e.cg_web_no_spells' }.freeze

      # Whether the profile draws the tab: below the maximum level, with the XP for a level or in the middle
      # of one. XP is spent when a level is finished, so a character in the middle of one still has it.
      def self.tab?(level:, xp:, advancing:, max_level:)
        return false if level.to_i >= max_level.to_i

        advancing ? true : xp.to_i >= ADVANCEMENT_XP_COST
      end

      def self.tab_for?(char)
        tab?(:level => char.pf2_level, :xp => char.pf2_xp, :advancing => char.advancing,
             :max_level => Global.read_config('pf2e', 'max_level'))
      end

      def self.of(char)
        max_level = Global.read_config('pf2e', 'max_level').to_i
        at_max = char.pf2_level.to_i >= max_level
        level = at_max ? max_level : char.pf2_level.to_i + 1
        facts = { :name => char.name, :level => level, :charclass => char.pf2_base_info['charclass'].to_s, :xp => char.pf2_xp.to_i }
        view = { :name => facts[:name], :level => level, :charclass => facts[:charclass], :xp => facts[:xp], :cost => ADVANCEMENT_XP_COST,
                 :stamp => AdvanceWeb.stamp_of(char) }

        return view.merge(advancing(char, facts)) if char.advancing

        refused = at_max ? Err.new(:cannot_advance, 'pf2e.already_max_level') : ChargenStep::CHECKS['can_start'].call(char, {})
        return view.merge(:state => 'ready', :intro => intro('ready', **facts), :start => { :line => t('pf2e.advance_web_start') }) unless refused

        view.merge(:state => 'blocked', :intro => intro('blocked', **facts), :reason => reason(refused, :level => level, :xp => facts[:xp]))
      end

      def self.advancing(char, facts)
        kinds = Pf2e.advancement_kinds(char).map { |kind, items| [ kind, left_lines(items) ] }
        left = kinds.flat_map(&:last)
        open = AdvanceControls.open(char, kinds)
        chosen = AdvanceGroups.of(char)

        {
          :state => 'advancing',
          :intro => intro('advancing', **facts),
          :chosen => chosen,
          :chosen_line => chosen.empty? ? t('pf2e.advance_web_chosen_none') : nil,
          :left => left,
          :finished => left.empty?,
          :open => open,
          :in_game => AdvanceControls.in_game_line(open),
          :words => PICKER_WORDS.transform_values { |key| t(key) },
          :spell_words => SPELL_WORDS.transform_values { |key| t(key) },
          :undo => ChargenView.undo(char, 'pf2e.advance_web_undo_stale'),
          :finish => finish(facts[:level], left.empty?),
          :reset => reset(facts[:level]),
          :swap => AdvanceMagicControls.swap(char),
          :companion => companion(char),
          :companion_name => companion_name(char),
          :familiar => familiar(char)
        }
      end

      # Whether the level can be finished, and what the tab asks before finishing it.
      def self.finish(level, ready)
        { :ready => ready, :line => ready ? t('pf2e.advance_web_finish_ready', :level => level) : t('pf2e.advance_web_finish_wait'),
          :question => t('pf2e.advance_web_finish_question', :level => level),
          :warning => t('pf2e.advance_web_finish_warning', :level => level, :cost => delimited(ADVANCEMENT_XP_COST)),
          :confirm => t('pf2e.advance_web_finish_confirm', :level => level), :cancel => t('pf2e.advance_web_finish_cancel') }
      end

      # What the tab asks before resetting the level.
      def self.reset(level)
        { :question => t('pf2e.advance_web_reset_question', :level => level), :warning => t('pf2e.advance_web_reset_warning'),
          :confirm => t('pf2e.advance_web_reset_confirm', :level => level), :cancel => t('pf2e.advance_web_reset_cancel') }
      end

      # The tab's opening sentences for each state. A blocked character has none: the reason opens the page.
      def self.intro(state, name:, level:, charclass:, xp:)
        return [] if state == 'blocked'

        if state == 'advancing'
          return [ t('pf2e.advance_web_advancing', :name => name, :level => level, :charclass => Pf2e.with_article(charclass.to_s.downcase)) ]
        end

        [ [ t('pf2e.advance_web_xp', :xp => delimited(xp), :level => level),
            t('pf2e.advance_web_cost', :cost => delimited(ADVANCEMENT_XP_COST)) ].join(' ') ]
      end

      # Why the level can't start, as a full sentence.
      def self.reason(err, level:, xp: 0)
        key = REASONS[err.key]
        return t(key, :level => level, :xp => delimited(xp), :cost => delimited(ADVANCEMENT_XP_COST)) if key

        ChargenView.plain(t(err.key, **CharState.symbolize(err.args)))
      end

      # Lines that name a box on the tab in bold. They come as HTML, from their markdown.
      FORMATTED = [ 'pf2e.advance_web_todo_familiar', 'pf2e.advance_web_todo_pet' ].freeze

      # What's left, from `advancement_items`' [ locale key, args ] pairs.
      def self.left_lines(items)
        items.map do |(key, args)|
          args ||= {}
          web = WEB_WORDING[key]&.call(args)
          key, args = web if web
          text = t(key, **args.transform_keys(&:to_sym))
          FORMATTED.include?(key) ? Website.format_markdown_for_html(text).to_s.strip : ChargenView.plain(text)
        end
      end

      # 2 as "2nd-level".
      def self.level_word(level)
        "#{Lookup.ordinal(level)}-level"
      end

      def self.feat_type(type)
        FEAT_TYPES.fetch(type.to_s, type.to_s)
      end

      # What the level does to their animal companion, or nil when it only raises its level.
      def self.companion(char)
        preview = Companion::Preview.for(char)
        return nil unless preview
        return nil if Array(preview['rows']).empty? && Array(preview['notes']).empty?

        rows = Array(preview['rows']).map do |(label, value)|
          if value.is_a?(Array)
            { :heading => ChargenView.plain(label), :rows => value.map { |(sub, subvalue)| { :heading => ChargenView.plain(sub), :text => ChargenView.plain(subvalue) } } }
          else
            { :heading => ChargenView.plain(label), :text => ChargenView.plain(value) }
          end
        end

        { :heading => ChargenView.plain(preview['heading']), :rows => rows, :notes => Array(preview['notes']).map { |note| ChargenView.plain(note) } }
      end

      # The name of an animal companion staff haven't approved yet, which the player may set during the level. It
      # isn't owed: the level can be finished without it.
      def self.companion_name(char)
        main = Companion.main(char)
        return nil unless main && !Companion.approved?(char)

        found = ChargenControls.companion_name(char)
        word = main['type'].present? ? main['type'].to_s.downcase : 'companion'

        found.merge(:hint => t('pf2e.advance_web_companion_name_hint', :creature => word))
      end

      # An approved familiar whose abilities the level adds to, or that the level has already changed: the
      # specific familiar and its choices, which the player needn't change. A familiar the level gave them is
      # one of the level's picks instead (`AdvanceControls.familiar`).
      def self.familiar(char)
        return nil unless Familiar.approved?(char)
        return nil unless familiar_raised?(char) || Array(Familiar.record(char)['level_changes']).any?

        shown = Familiar.details(char)
        creature = ChargenCreaturePicks.creature(char)

        { :optional => true, :creature => creature, :title => creature == 'pet' ? 'Your Pet' : 'Your Familiar',
          :specific => ChargenControls.specific_familiar(char, shown), :choices => ChargenControls.familiar_choices(char, shown),
          :approval => approval(creature) }
      end

      # A familiar's line says which changes go to staff (`Familiar.switch?`). A pet can't be a specific familiar.
      def self.approval(creature)
        creature == 'pet' ? t('pf2e.advance_web_familiar_approval', :creature => creature) : t('pf2e.advance_web_familiar_specific_approval')
      end

      FAMILIAR_ABILITIES = 'system.attributes.familiarAbilities.value'.freeze

      # Whether the level gives the familiar more abilities than the sheet does.
      def self.familiar_raised?(char)
        Paths.current(char, FAMILIAR_ABILITIES).to_i > Paths.held(char, Domains.slug('familiarAbilities.value')).to_i
      end

      # 1250 as "1,250".
      def self.delimited(number)
        number.to_i.to_s.gsub(/(\d)(?=(\d{3})+\z)/, '\1,')
      end
    end
  end
end
