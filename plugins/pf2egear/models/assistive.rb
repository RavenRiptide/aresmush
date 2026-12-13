module AresMUSH
  # An assistive item (`pf2e_assistiveitems.yml`): a cane, corrective lenses, a prosthesis, a wheelchair, or a
  # companion chair. It works while it's equipped, which is how a face mask's bonus against airborne disease
  # reaches its wearer's saves (`Pf2egear.effective_items`).
  class PF2AssistiveItem < Ohm::Model
    include ObjectModel

    attribute :name
    attribute :nickname
    attribute :bulk, :type => DataType::Float, :default => 0
    attribute :traits, :type => DataType::Array, :default => []
    attribute :level, :type => DataType::Integer, :default => 0
    attribute :price, :type => DataType::Integer, :default => 0
    attribute :use, :type => DataType::Hash, :default => {}
    attribute :equipped, :type => DataType::Boolean, :default => false

    reference :character, "AresMUSH::Character"
    # An encounter's copy of a character's item, taken as they entered it: the encounter reads and changes
    # this, never the item itself. `copied_from` is the character's own item.
    reference :state, "AresMUSH::Pf2eCombatantState"
    attribute :copied_from

    # What made it, where a character did not simply have it - `loot`, `advanced alchemy`, `crafting` - and
    # how long it lasts: `encounter` for what goes when the encounter that made it does, `rest` for what
    # lasts until the next daily preparations. Nothing means it is theirs to keep (`Pf2e::Equipment`).
    attribute :granted_by
    attribute :expires
    reference :bag, "AresMUSH::PF2Bag"

    # The animal companion wearing it, by the companion's id, and whether the companion has invested it
    # (`Pf2e::Companion::Gear`). A companion chair or a guide harness stays in the character's inventory,
    # but its Bulk isn't theirs.
    attribute :companion
    attribute :companion_invested, :type => DataType::Boolean

  end
end
