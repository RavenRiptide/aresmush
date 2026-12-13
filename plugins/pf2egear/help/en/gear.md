---
toc: Pathfinder Second Edition
summary: Managing Gear and Inventory
aliases:
- inventory
- inv
- bag
- item
- use
---

# Pathfinder 2E Inventory - Managing Your Gear

There are eight categories of gear in Emblem of Ea's inventory system.

* Weapons (weapons) - Weapons, including any held item that can be used like a wand or a stave.
* Armor (armor) - All types of armor.
* Shields (shields) - All types of shields. Note that a boss or spikes for a shield are considered a weapon linked to the shield.
* Magic Items (magicitem) - Wearable magical items such as boots, cloaks, rings, etc. If it can be invested, it's in this category.
* Bags and Containers (bags) - Backpacks, bags of holding, belt pouches, and similar.
* Consumables (consumables) - Potions, oils, alchemical items, etc.
* Gear (gear) - Adventuring gear such as grappling hooks, ladders, etc.
* Assistive Items (assistive) - Canes, crutches, corrective lenses, hearing aids, prostheses, wheelchairs, and similar, including companion chairs and guide harnesses for an animal companion. Chair storage for a wheelchair is a bag.

## Inventory Commands

`gear [<target>]`: See your gear inventory, or if you're a game admin, someone else's gear inventory by supplying an optional <target>. (Aliases: `i`, `inv`, `inventory`)
%t **Note:** Under each weapon, armor, or shield with runes, `gear` lists them in short form, such as `Runes: +1 Striking; Flaming`. For more information about an item's runes and talismans, see `item/view`.
`gear/rename <category>/<item number> = <nickname>`: Give a weapon, armor, magic item, bag, shield, or assistive item a nickname. This can be helpful to identify which item is which at a glance.
`item/view <category> = <item number>`: See more details about a weapon, armor, shield, magic item, or assistive item. (Alias: `gear/view`)
`gear/attach <shield number> = <weapon number>`: Attaches a shield boss or shield spikes from your weapons to one of your shields, such as `gear/attach 0=3`. Find the numbers with `gear`.
`gear/detach <shield number>`: Detaches the shield boss or shield spikes from a shield.
%t **Note:** A shield can have one shield boss or shield spikes attached at a time. A Strike with an attached shield boss or shield spikes counts as a weapon of the shield's precious material, if the shield has one. You can't attach or detach while you're in a running encounter.

For equipping and investing gear, see `help equip`.

## Bag Commands

These commands are specifically related to managing bags. You must buy a bag before you can use it to manage your gear.

`bag <#>`: View the contents of bag `<#>`.
`bag/store <category>/<item number> = <#>[/<quantity>]`: Store an item from your inventory in bag number `<#>`. Without a quantity, the whole stack goes in. (Alias: `bag/put`)
`bag/retrieve <category>/<item number> = <#>[/<quantity>]`: Take an item out of bag number `<#>` and put it in your inventory. Without a quantity, the whole stack comes out. (Alias: `bag/get`)

%t **Note:** A bag holds only what its limits allow: a total Bulk, a number of items, or a largest item, depending on the bag. Unequip or uninvest an item before you store it. You can't store or retrieve an item you carried into a running encounter.

%t **Note:** A bag's contents count toward your Bulk, except that the first 2 Bulk in a backpack or chair storage don't count, and an extradimensional container, such as a spacious pouch, doesn't count its contents at all. The container's own Bulk always counts.
%t **Note:** You get those 2 free Bulk only once, however many backpacks and chair storage you have. `bag <#>` shows a bag's load as if it were your only one.

## Using Items

Using items in PF2 is not limited to consumables. Not all items can be used. If you think an item should be usable and is not, bring it to the attention of the game admins. 

`use <category> = <item number>[/<option>]`: Uses an item in your inventory. `<option>` should only be specified if there is more than one possible use for the item, which is true of some weapons and magic items. `item/view` should tell you whether this is the case.
