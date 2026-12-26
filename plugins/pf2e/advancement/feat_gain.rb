module AresMUSH
  module Pf2e
    module Advancement

      # Everything gaining a feat implies, in one place.
      #
      # A feat reaches a character three ways: typed at `advance/feat`, handed over by a choice
      # that draws from a feat pool (a Swashbuckler's Stylish Tricks, an Investigator's Skillful
      # Lessons), or granted outright by an archetype. All three run the same consequences, which
      # is what this module is for - 56 feats with `grants` and 16 Dedications are reachable
      # through a choice pool, so a path that applies only a subset is a path that hands out an
      # incomplete feat.
      #
      # EFFECTS is the whole list, in order. Every path runs all of it.
      #
      # Not pure: skills, magic and features live on Ohm objects rather than in CharState, so
      # applying them means touching the character. What this makes legible and testable is the
      # sequence and the decisions.
      module FeatGain

        # A feat's consequences, applied in this order. `when` decides whether a row runs;
        # `apply` returns messages, and may push a callable onto ctx[:after_save] for work that
        # has to happen once the draft is written (staging a choice re-reads the character).
        EFFECTS = [
          {
            'name' => 'record',
            'when' => lambda { |_ctx| true },
            'apply' => lambda { |ctx| FeatGain.record(ctx) }
          },
          {
            'name' => 'dedication',
            'when' => lambda { |ctx| FeatGain.dedication?(ctx[:details]) && ctx[:to_assign]['archetype'].blank? },
            'apply' => lambda { |ctx| FeatGain.dedication(ctx) }
          },
          {
            'name' => 'grants',
            'when' => lambda { |ctx| ctx[:details]['grants'] },
            'apply' => lambda { |ctx| FeatGain.grants(ctx) }
          },
          {
            'name' => 'magic',
            'when' => lambda { |ctx| ctx[:details]['magic_stats'] },
            'apply' => lambda { |ctx| FeatGain.magic(ctx) }
          },
          {
            'name' => 'at_level',
            'when' => lambda { |_ctx| true },
            'apply' => lambda { |ctx| FeatGain.at_level(ctx) }
          },
          {
            'name' => 'archetype breadth',
            'when' => lambda { |ctx| ctx[:details]['archetype_breadth'] },
            'apply' => lambda { |ctx|
              ArchetypeBreadth.stage(ctx[:char], Array(ctx[:details]['assoc_archetype']).first,
                ctx[:to_assign], ctx[:advancement])
            }
          },
          {
            'name' => 'choice',
            'when' => lambda { |_ctx| true },
            'apply' => lambda { |ctx| FeatGain.choice(ctx) }
          },
          # Its repeat picks due at the level it is taken at. Earlier ones are not owed: a repeat pick
          # is for each level gained while holding the feat.
          {
            'name' => 'repeat picks',
            'when' => lambda { |ctx| Pf2e.level_choices(ctx[:details]).any? },
            'apply' => lambda { |ctx| FeatGain.level_choices(ctx) }
          },
          # A book of spells beside the repertoire, with how to learn into it and prepare from it.
          {
            'name' => 'spell book',
            'when' => lambda { |ctx| ctx[:details]['spell_book'].is_a?(Hash) },
            'apply' => lambda { |ctx|
              book = ctx[:details]['spell_book'].merge('feat' => ctx[:feat])

              [ [ nil, Pf2emagic::SpellBooks.instructions(book) ] ]
            }
          },
          # A familiar or pet to set up: its details, and when staff approve them. A witch familiar taking
          # over the one they have keeps that one's details instead, and says so.
          {
            'name' => 'familiar',
            'when' => lambda { |ctx| Familiar.source?(ctx[:details]) },
            'apply' => lambda { |ctx| [ [ nil, FeatGain.taken_over(ctx) || FeatGain.familiar_gained(ctx) ] ] }
          },
          # A witch familiar taking over the one they have: the basic feat that gave it is retrained this
          # level (Familiar.stage_retrains), which only an open level can hold. After the familiar row, so
          # the player reads that the familiar was replaced before they read what that costs.
          {
            'name' => 'familiar takeover',
            'when' => lambda { |ctx| FeatGain.takeover?(ctx) },
            'apply' => lambda { |ctx| Familiar.stage_retrains(ctx[:char], ctx[:advancement]) }
          },
          # A feat staff set up by hand - Bloodline Mutation's traits and benefits, Verdant Weapon's
          # ikon - tells the player what to put in a request for.
          {
            'name' => 'staff request',
            'when' => lambda { |ctx| ctx[:details]['staff_request'].present? },
            'apply' => lambda { |ctx|
              [ [ 'pf2e.feat_staff_request', { :feat => ctx[:feat], :details => ctx[:details]['staff_request'] } ] ]
            }
          },
          # In chargen, a feat a held feat hands over once its prerequisites are met: this feat may be the
          # one handing it over, or may have met them. Last, once this feat's own grants are applied. A
          # level-up asks as it commits instead (`do_advancement`).
          {
            'name' => 'feats once eligible',
            'when' => lambda { |ctx| ctx[:chargen] },
            'apply' => lambda { |ctx|
              ctx[:after_save] << lambda { EligibleFeats.settle!(ctx[:char], ctx[:client]).map { |msg| [ nil, msg ] } }

              []
            }
          }
        ].freeze

        # Applies every effect to the draft hashes passed in. Returns
        # { :messages => [...], :after_save => [callables] } - the caller writes the draft, then
        # runs the callables.
        #
        # `bucket` is the feat list it belongs in. advance/feat uses the slot the player is
        # filling; a feat arriving from a choice uses the feat's own first type.
        #
        # `choice_filter` narrows the feat's own choice for this taking only, as a pool held to some
        # skills holds an Assurance taken from it to the same skills.
        #
        # `chain` names the feats that handed this one over, so a grant that leads back to itself stops.
        def self.apply(char, fname, details, bucket:, to_assign:, advancement:, client: nil, choice_filter: nil, chain: [])
          # DraftSheet is the one place that knows whether a level is open, and which level a rule
          # is measured against while it is. Chargen has nothing that drains staged grants, so it
          # applies a feat's block outright - see `grants`.
          draft = DraftSheet.of(char)
          chargen = !draft.drafting?

          ctx = {
            :char => char,
            :feat => fname,
            :details => details,
            :bucket => bucket.to_s,
            :to_assign => to_assign,
            :advancement => advancement,
            :client => client,
            :chargen => chargen,
            :level => draft.level,
            :choice_filter => choice_filter,
            :chain => chain + [ fname ],
            :after_save => []
          }

          messages = EFFECTS.flat_map do |effect|
            next [] unless effect['when'].call(ctx)

            Array(effect['apply'].call(ctx))
          end

          { :messages => messages.compact, :after_save => ctx[:after_save] }
        end

        def self.dedication?(details)
          Array(details['feat_type']).any? { |t| t.to_s.casecmp?('Dedication') }
        end

        # ------------------------------------------------------------------------------
        # The effects
        # ------------------------------------------------------------------------------

        def self.record(ctx)
          feats = (ctx[:advancement]['feats'] ||= {})
          feats[ctx[:bucket]] = Array(feats[ctx[:bucket]]) + [ ctx[:feat] ]

          []
        end

        def self.dedication(ctx)
          archetype = Array(ctx[:details]['assoc_archetype']).first

          return [] if archetype.blank?

          ctx[:to_assign]['archetype'] = archetype

          # Written here rather than left for the caller's save: the archetype slots are a
          # character attribute, not part of the draft the caller promised to write, so a caller
          # that does not save loses the archetype.
          ctx[:char].update(:pf2_archetypeinfo => Onboarding.claim_slot(ctx[:char].pf2_archetypeinfo || {}, archetype))

          messages = Onboarding.apply(ctx[:char], archetype, ctx[:to_assign], ctx[:advancement])

          messages + [ [ 'pf2e.adv_archetype_assigned', { :archetype => archetype } ] ]
        end

        # A feat's grants split into what lands now and what waits for advance/done. Skills
        # among them are trained through the shared helper, so a grant of a skill the character
        # already has turns into a free pick rather than being lost.
        #
        # Chargen does not split them at all. The 'advance' half is staged against an
        # advance/done that chargen never runs, and pf2_advancement is discarded outright when
        # the character is approved, so a grant staged during chargen is simply lost. Chargen
        # applies the whole block immediately instead - the same path cg_lock_base_options takes
        # for the feats an ancestry or background hands over.
        def self.grants(ctx)
          return apply_grants_now(ctx, ctx[:details]['grants']) if ctx[:chargen]

          assessed = Pf2e.assess_feat_grants(ctx[:details]['grants'])

          now = assessed['assign'].empty? ? nil : assessed['assign']
          later = assessed['advance'].empty? ? nil : assessed['advance']
          messages = []

          if later && later['skill']
            result = Pf2e.add_training_skills(ctx[:char], later['skill'], ctx[:to_assign], ctx[:advancement])

            if result[:free_count].to_i > 0
              messages << [ 'pf2e.adv_free_skill_open', { :item => "#{ctx[:feat]} feat" } ]
            end

            duplicate = Pf2e.duplicate_skill_message(result, "#{ctx[:feat]} feat")
            messages << duplicate if duplicate

            later = later.reject { |key, _v| key == 'skill' }
            later = nil if later.empty?
          end

          # A feat handed over is gained in the level, so its own choice is asked before advance/done.
          if later && later['feat']
            gained = apply_granted(ctx[:char], later['feat'], :to_assign => ctx[:to_assign], :advancement => ctx[:advancement],
                                   :client => ctx[:client], :chain => ctx[:chain])
            messages.concat(gained[:messages])
            ctx[:after_save].concat(gained[:after_save])

            later = later.reject { |key, _v| key == 'feat' }
            later = nil if later.empty?
          end

          messages << [ 'pf2e.advancement_feat_grants_addl', { :element => 'item' } ] if later

          # The 'assign' half opens slots the player fills before advance/done, so it is applied
          # now and speaks for itself. Nothing drains to_assign['grants'], and Outstanding counts
          # whatever sits there as an unresolved item, which refuses advance/done.
          messages.concat(apply_grants_now(ctx, now)) if now

          if later
            grants = (ctx[:advancement]['grants'] ||= {})
            grants[ctx[:feat]] = later
          end

          messages
        end

        # Applies a grants block through the live-character path, once the draft is written.
        #
        # Deferred rather than called here, because do_feat_grants writes the character and
        # re-reads pf2_to_assign itself. Run inline it would read the draft the caller has not
        # saved yet, and its own write would then be clobbered by the caller's save.
        # ctx[:after_save] is the hook for exactly this - see `choice`.
        def self.apply_grants_now(ctx, payload)
          return [] if payload.blank?

          char = ctx[:char]
          client = ctx[:client]
          charclass = char.pf2_base_info['charclass']

          ctx[:after_save] << lambda do
            # do_feat_grants renders its own text, so it is passed through already rendered.
            # Deduplicated because a grant of two open skills - Natural Skill's two - answers
            # with the same sentence once per skill, and saying it twice tells the player
            # nothing the count in cg/review does not.
            Pf2e.do_feat_grants(char, payload, charclass, client).uniq.map { |msg| [ nil, msg ] }
          end

          []
        end

        # Feats a grants block hands over while a level is open, each gained through `apply` as a picked
        # feat is, so its own choice opens in the draft for advance/info and advance/option. Held to what
        # Pf2e.grant_feats holds a grant to: the feat's class or ancestry and its repeat limit, with the
        # prerequisites waived where the entry says so. The one-familiar and one-companion rules belong
        # to whatever handed the feat over. Answers { :messages, :after_save } as `apply` does.
        def self.apply_granted(char, entries, to_assign:, advancement:, client: nil, chain: [])
          result = { :messages => [], :after_save => [] }

          Array(entries).each do |entry|
            parsed = Pf2e.granted_feat_entry(entry)
            next unless parsed

            fname, label, source, filter, waived = parsed
            found = Pf2e.get_feat_details(fname)

            if found.is_a?(String)
              Global.logger.error "A feat grant names '#{fname}', which did not resolve (#{found})."
              next
            end

            name, details = found
            next unless grantable?(char, name, details, waived, advancement, chain)

            gained = apply(char, name, details,
              :bucket => Pf2e.feat_bucket(details),
              :to_assign => to_assign,
              :advancement => advancement,
              :client => client,
              :choice_filter => filter,
              :chain => chain)

            result[:messages].concat(gained[:messages])
            result[:after_save].concat(gained[:after_save])

            label = Pf2e.granted_choice_label(char, source) if source.present?
            result[:after_save] << lambda { answer_granted_choice(char, name, details, label, client) } if label.present?
          end

          result
        end

        def self.grantable?(char, name, details, waived, advancement, chain)
          if chain.any? { |held| held.to_s.casecmp?(name) }
            Global.logger.warn "#{char.name} was granted '#{name}' by a chain that leads back to it (#{chain.join(' > ')})."
            return false
          end

          checked = waived ? details.merge('prereq' => nil) : details
          checked = checked.reject { |key, _| %w{familiar pet companion}.include?(key) }
          level = DraftSheet.of(char).level

          unless Pf2e.can_take_feat_details?(char, name, checked, level, choice_gate: false)
            Global.logger.warn "#{char.name} was granted '#{name}' but does not qualify for it."
            return false
          end

          repeat = Pf2e.feat_repeat_block(char, name, details, taken_in_flight(char, name, advancement), level)

          if repeat
            Global.logger.warn "#{char.name} was granted '#{name}' and may not hold it again: #{repeat}"
            return false
          end

          true
        end

        # Times the feat is held, counting the draft hash being built, which the character has not saved yet.
        def self.taken_in_flight(char, name, advancement)
          matches = lambda { |list| Array(list).count { |f| f.to_s.casecmp?(name.to_s) } }
          held = matches.call((char.pf2_feats || {}).values.flatten)
          staged = matches.call((advancement['feats'] || {}).values.flatten)

          [ Pf2e.feat_taken_count(char, name), held + staged ].max
        end

        # A granted feat whose entry names its choice, such as a deity's divine skill, answers it once the
        # draft is written. The slot stays open for the player when the named option isn't one on offer.
        def self.answer_granted_choice(char, name, details, label, client)
          char = Character[char.id]
          block = Pf2e.feat_choice_def(details)
          option = block && Pf2e.match_choice_option(char, name, block, label)

          unless option
            Global.logger.error "Granted feat '#{name}' names choice '#{label}', which is not an available option for #{char.name}."
            return []
          end

          Pf2e.resolve_feat_choice(char, name, block, option, client).map { |msg| [ nil, msg ] } +
            [ [ 'pf2e.choice_granted', { :choice => name, :value => option } ] ]
        end

        def self.apply_slots(ctx, *deltas)
          updated = Slots.apply(ctx[:to_assign], deltas.flatten)

          ctx[:to_assign].replace(updated) unless updated.is_a?(Err)

          updated
        end

        # Chargen applies a feat's magic outright, for the reason `grants` does: staged in the
        # draft, an innate spell is discarded at approval and the character never has it.
        def self.magic(ctx)
          return apply_magic_now(ctx) if ctx[:chargen]

          options = Pf2e.stage_feat_magic_stats(ctx[:char], ctx[:feat], ctx[:details], ctx[:to_assign], ctx[:advancement])

          return [ [ 'pf2e.feat_grants_magic', {} ] ] if options.empty?

          # Already rendered text rather than locale keys.
          Pf2e.magic_option_messages(options).map { |msg| [ nil, msg ] }
        end

        # Through the path chargen already takes for the feats a class or background hands over.
        # Deferred for the reason apply_grants_now is: update_magic writes pf2_to_assign itself.
        def self.apply_magic_now(ctx)
          char = ctx[:char]
          details = ctx[:details]
          client = ctx[:client]
          charclass = char.pf2_base_info['charclass']

          ctx[:after_save] << lambda do
            # do_feat_magic_stats renders its own text, so it is passed through already rendered.
            Pf2e.do_feat_magic_stats(char, details, charclass, client).map { |msg| [ nil, msg ] }
          end

          []
        end

        # Clauses keyed to a level the character has already reached, including the one they
        # are gaining now. These stage a grants block like any other, so chargen applies them
        # outright for the same reason `grants` does. Archetype spellcasting among them is staged
        # for the archetype instead - see LevelClauses.
        def self.at_level(ctx)
          Pf2e.feat_at_level_catch_up(ctx[:details], ctx[:level]).flat_map do |level, payload|
            magic, rest = LevelClauses.split(payload)

            unless rest.empty?
              if ctx[:chargen]
                apply_grants_now(ctx, rest)
              else
                grants = (ctx[:advancement]['grants'] ||= {})
                grants["#{ctx[:feat]} (level #{level})"] = rest
              end
            end

            LevelClauses.archetype_magic(ctx[:char], ctx[:feat], magic, ctx[:to_assign], ctx[:advancement]) +
              [ [ 'pf2e.feat_level_clause_applied', { :feat => ctx[:feat], :level => level } ] ]
          end
        end

        # A feat carrying its own choice. One decided by current state is resolved here rather
        # than asked about; one with nothing left to give is not opened at all.
        def self.choice(ctx)
          block = Pf2e.feat_choice_def(ctx[:details])
          instance = Pf2e.feat_taken_count(ctx[:char], ctx[:feat]) + 1

          block = nil unless Pf2e.feat_choice_opens_at?(block, instance) && Pf2e.feat_choice_open_to?(ctx[:char], block)

          return [] unless block

          count = Pf2e.choice_count(ctx[:char], block)

          return [] if count < 1

          automatic = Pf2e.auto_choice?(block)
          label = automatic ? Pf2e.auto_choice_label(ctx[:char], block, ctx[:advancement]) : nil

          # Opening the feat's own choice is the same operation as opening any other slot, and
          # FeatSlots is what says so.
          if !automatic || label
            apply_slots(ctx, FeatSlots.deltas(ctx[:feat], ctx[:details], :opens_choice => true, :choice_count => count))
          end

          # One entry per slot this taking opened, so each of its picks is held to the narrowing.
          count.times { Pf2e.store_choice_filter(ctx[:to_assign], ctx[:feat], ctx[:choice_filter]) } unless automatic

          return opened(ctx, block) unless automatic
          return [ [ 'pf2e.choice_auto_none', { :choice => ctx[:feat] } ] ] unless label

          # Resolving the choice re-reads and saves the character, so it waits until the draft is
          # written.
          feat = ctx[:feat]
          char = ctx[:char]
          client = ctx[:client]

          ctx[:after_save] << lambda do
            Pf2e.resolve_feat_choice(char, feat, block, label, client).map { |msg| [ nil, msg ] } +
              [ [ 'pf2e.choice_auto_resolved', { :choice => feat, :value => label } ] ]
          end

          []
        end

        # What to set up for a new familiar or pet, and when staff approve it. A pet also chooses its two
        # abilities.
        def self.familiar_gained(ctx)
          # Witch Dedication's familiar comes from a patron, whom staff approve in the same request.
          if takeover?(ctx)
            return [ t('pf2e.familiar_gained_witch'), patron_request, t('pf2e.familiar_gained_help_advance') ].join(' ')
          end

          pet = ctx[:details]['pet'] == true && ctx[:details]['familiar'] != true
          parts = [ t(pet ? 'pf2e.familiar_gained_pet' : 'pf2e.familiar_gained') ]
          parts << t('pf2e.familiar_gained_pet_abilities') if pet
          parts << t(ctx[:chargen] ? 'pf2e.familiar_gained_chargen' : 'pf2e.familiar_gained_advance')
          parts << t(ctx[:chargen] ? 'pf2e.familiar_gained_help_chargen' : 'pf2e.familiar_gained_help_advance')

          parts.join(' ')
        end

        # A spellbook familiar (Witch Dedication) taken in a level, which takes over any they have.
        def self.takeover?(ctx)
          !ctx[:chargen] && Familiar.source?(ctx[:details]) && Familiar.kind_of(ctx[:details]) == 'spellbook'
        end

        # What to say when a witch familiar takes over the one they have, or nil when they had none. Its
        # details carry over, so there is nothing to set unless they want a change.
        def self.taken_over(ctx)
          return nil unless takeover?(ctx)

          old = Familiar.replaced(ctx[:char], ctx[:feat])
          return nil unless old

          said = old['name'].blank? ? t('pf2e.familiar_taken_over_unnamed') : t('pf2e.familiar_taken_over', :name => old['name'])

          [ said, t('pf2e.familiar_change_details'), patron_request, t('pf2e.familiar_gained_help_advance') ].join(' ')
        end

        # That the approval request at the end of the level approves the patron too, and where the template
        # for describing one is.
        def self.patron_request
          t('pf2e.familiar_patron_request', :url => Familiar.patron_wiki_url)
        end

        def self.level_choices(ctx)
          Pf2e.level_choices_due(ctx[:details], ctx[:level]).filter_map do |name, block|
            count = Pf2e.choice_count(ctx[:char], block)

            next if count < 1

            Pf2e.open_feat_choice(ctx[:to_assign], name, count)

            [ 'pf2e.choice_opened', {
                :choice => name,
                :summary => Pf2e.with_article(Pf2e.choice_summary(block)),
                :cmd => Pf2e.choice_info_cmd(ctx[:char])
              } ]
          end
        end

        def self.opened(ctx, block)
          [ [ 'pf2e.choice_opened', {
                :choice => ctx[:feat],
                :summary => Pf2e.with_article(Pf2e.choice_summary(block)),
                :cmd => Pf2e.choice_info_cmd(ctx[:char])
              } ] ]
        end

        # ------------------------------------------------------------------------------
        # Speaking
        # ------------------------------------------------------------------------------

        # A message is [ locale_key, args ], or [ nil, text ] for one already rendered.
        def self.render(messages)
          Array(messages).map { |key, args| key.nil? ? args : t(key, **(args || {})) }
        end

        def self.emit!(client, messages)
          render(messages).each { |msg| client.emit_ooc msg }
        end
      end
    end
  end
end
