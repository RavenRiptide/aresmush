module AresMUSH
  module Pf2e
    module Advancement

      # Abandoning an advancement. The picks live in pf2_advancement and pf2_to_assign, so
      # throwing those away throws away the level-up. The one thing a pick writes before the
      # level is committed is the archetype slot a Dedication claims, which is put back here.
      module Lifecycle

        def self.reset(state, _args = {})
          Ok.new(:state => state.merge(
              'to_assign' => {},
              'advancement' => {},
              'archetypes' => Archetypes.undo_advancement(state)
            ))
            .with_message('pf2e.adv_reset_ok')
        end
      end
    end
  end
end
