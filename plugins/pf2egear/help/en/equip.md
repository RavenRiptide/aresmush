---
toc: Pathfinder Second Edition
summary: Managing Gear and Inventory
aliases:
- invest
- uninvest
- equip
- unequip
---

# Equipping And Investing Items

In order for weapons, armor, shields, magic items, and assistive items to be useful, they must be equipped, invested, or both, depending on what they are. Weapons, armor, shields, and assistive items can be equipped; weapons, armor, magic items, and bags with the _invested_ trait can be invested, such as a voyager's pack with `invest bags/0`.

Equipping and investing an item both take effect immediately. Your daily preparations invest the same items again each day, so an item stays invested until you `uninvest` it.

A few things to be aware of: 
* You cannot equip or invest an item that is in a bag. The item must be in your main inventory.
* An assistive item works only while it's equipped, such as a basic face mask's +1 to saves against airborne diseases. To claim a bonus like the mask's, add the circumstance to the roll, such as `roll fortitude/disease`. You can't equip an item your animal companion wears, such as a guide harness.
* Equip a wheelchair, such as a traveler's chair, while you ride in it. Its own Bulk doesn't count toward yours while it's equipped, but what you stow in its chair storage does. You can ride one wheelchair at a time.
* Most characters can only invest ten items on any given day. The feat Incredible Investiture expands this to 12. 
* An item your animal companion wears is invested by your companion and doesn't count toward your limit. For more information about companion gear, see `help companions`.
* Once you invest an item, the code will assume you want to invest that item daily, and will continue to invest that item at daily prep unless you `uninvest` it. This is because most people will invest the same items daily most of the time, changing what is invested only occasionally or for a specific purpose. 

## Commands

`gear/equip <category> = <item number>`: Equips the specified item in `<category>`. (Alias: `equip`)
%t **Note:** While you have a Large weapon equipped, you're clumsy 1. The condition ends when you unequip the weapon. Only a barbarian with the Giant instinct can equip one.
%t **Note:** If you have Blessed Shield, the shield you have equipped gains its Reinforcing rune, or its +1 Hardness, right away. `gear` and `item/view` show it. When you unequip the shield, it goes back to its own Hardness and Hit Points, and it can show 0 Hit Points if it was damaged. Equip it again to bring back the rest.
`gear/unequip <category> = <item number>`: Unequips the specified item in `<category>`. (Alias: `unequip`)

`gear/invest <category> = <item number>`: Invests the item numbered `<item number>` in `<category>`, now and at each day's preparations. List several items separated by spaces to invest them all at once. (Alias: `invest`)
%t **Note:** Some magic items, such as handwraps of mighty blows, are in the weapons or armor category.
%t **Note:** In an encounter that's already running, a newly invested item takes effect the next time the GM rests you (see `help rest`).
`gear/invest <category> = <item number>/<choice>`: Invests an item that requires a choice when you invest it, such as a Charm of Resistance's damage type or an Entertainer's Cincture's skill, with the choice you specify (`<choice>`). If you leave out the choice, the game lists the choices and doesn't invest the item. `item/view` shows the choice you made. (Alias: `invest`)
%t **Note:** To change your choice, `uninvest` the item, then invest it again with the new choice.
%t **Note:** Some items require more than one choice. Specify them in order, separated by slashes, such as `invest magicitem/0/athletics/Kamin` for a crown of intellect's skill and language.

### Apex items
An invested apex item raises one of your attribute modifiers by 1, or to +4, whichever is higher. Your sheet marks the raised attribute `(apex)`, and `item/view` shows which attribute an apex item raises.
%t **Note:** You can have only one apex item invested at a time. To swap, `uninvest` the one you have, then invest the other. The new one counts after the GM next rests you (see `help rest`).
%t **Note:** An apex item that raises Intelligence requires a skill and a language the first time you invest it. You're trained in that skill while the item counts. `item/view` shows the skill and language. The language isn't added to your sheet's language list.
`gear/uninvest <category> = <item number>`: Uninvests the item numbered `<item number>` in `<category>`, now and at each day's preparations. (Alias: `uninvest`)