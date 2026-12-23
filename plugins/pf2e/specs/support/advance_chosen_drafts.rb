module AresMUSH
  module Pf2e
    # Level-up drafts that cover each shape "Options So Far" draws: a feat with its choice, open slots,
    # retrains, class options and archetype picks, a nested proficiency hash, and innate spells.
    module AdvanceChosenDrafts
      MADE_RETRAIN = { 'feat' => 'Animal Accomplice', 'bucket' => 'charclass', 'level' => 1, 'from' => 'Animal Accomplice',
                       'also' => [ 'Pet' ], 'to' => 'Reach Spell' }.freeze
      OWED_RETRAIN = { 'feat' => 'Familiar', 'bucket' => 'charclass', 'level' => 1, 'from' => 'Familiar', 'also' => [],
                       'to' => nil }.freeze

      DRAFTS = {
        'feat_choice' => {
          'advancement' => { 'feats' => { 'charclass' => [ 'Barbarian Dedication' ], 'skill' => [ 'Assurance', 'open' ] },
                             'hit points' => 10, 'charclass_features' => [ 'Bravery', 'Shield Block' ] },
          'to_assign' => { 'feat_choices' => { 'Assurance' => [ 'Athletics' ] } }
        },
        'open_slots' => {
          'advancement' => { 'raise skill' => [ 'Athletics', 'open' ], 'raise ability' => %w(open open open open),
                             'languages' => [ 'open' ], 'repertoire' => { '1' => [ 'Fear', 'open' ] }, 'feats' => { 'ancestry' => [ 'open' ] } },
          'to_assign' => {}
        },
        'retrains' => {
          'advancement' => { 'retrains' => [ MADE_RETRAIN, OWED_RETRAIN ] },
          'to_assign' => {}
        },
        'class_options' => {
          'advancement' => { 'charclass_feature option' => { 'Fighter Weapon Mastery' => 'Axe', 'Other Feature' => [ 'One', 'Two' ] } },
          'to_assign' => { 'archetype' => 'Barbarian', 'archetype_specialty' => 'open',
                           'archetype specialty choice' => { 'Barbarian' => { 'choice' => 'Fury Instinct' } } }
        },
        'nested' => {
          'advancement' => { 'combat_stats' => { 'proficiencies' => { 'weapon prof' => { 'martial' => { 'rank' => 'expert', 'note' => { 'a' => 'b' } },
                                                                                           'simple' => 'expert' } },
                                                 'perception' => 'expert', 'saves' => [ 'fortitude', 'reflex' ] },
                             'key abil' => 'strength', 'empty list' => [] },
          'to_assign' => {}
        },
        'innate' => {
          'advancement' => { 'magic_stats' => { 'Gnome Obsession' => { 'innate_spell' => { 'name' => [ 'Daze' ], 'level' => 'cantrip',
                                                                                         'tradition' => 'occult', 'cast_stat' => 'charisma' } },
                                                'Open Feat' => { 'innate_spell' => { 'name' => [ 'open' ], 'level' => 1 } },
                                                'Spell Feat' => { 'spell abil' => 'charisma' } },
                             'innate_top' => { 'innate_spell' => { 'name' => [ 'Light' ], 'level' => 'cantrip', 'tradition' => [ 'arcane', 'divine' ] } } },
          'to_assign' => {}
        }
      }.freeze
    end
  end
end
