---
toc: Alt Tracking
summary: Staff commands for managing registrations and bans.
aliases:
- unregister
- unban
- ban_history
---
# Managing Alts

> **Permission Required:** `alts <name or email>`, `alt/add`, and `alt/unregister` require the manage\_alts permission. `alt/unban` requires the Admin role, as `ban` does.

`alts <name or email>`: Shows the registration for `<email>`, or for the player who plays `<name>`: the email, the code word, the registered characters, and any bans.
%t **Note:** Searching by name also finds banned players who had a character named `<name>` when staff banned them, even if that character has since been renamed or deleted.
`alt/add <name>=<existing alt>`: Registers `<name>` to the same email as `<existing alt>`, and removes `<name>` from `<name>`'s current registration. You don't need the player's code word.
`alt/unregister <name>`: Unregisters `<name>`. `<name>` stays approved. For more information about unapproving a character, see `help manage_apps`.

### Bans

`ban <name>=<reason>` bans the player who plays `<name>`, along with every character registered to their email. For more information about what a ban does, see `help ban`. The ban's record shows in `alts`: who banned the player, when, the reason, the trouble job, and the characters registered at the time.

`alt/unban <name or email>`: Lifts a player's ban. It unblocks the player's email and the sites the ban blocked, and records who lifted the ban and when.
%t **Note:** The ban reset the characters' passwords, and lifting it doesn't restore them. To give the player a new password, use `password/reset <name>`.
%t **Note:** `ban/remove <site>` unblocks one site and leaves the player's email banned. Use `alt/unban` to lift the whole ban.
%t **Note:** A ban from before the game kept a record of banned players' characters shows only its reason in `alts`. `alt/unban` unblocks its email, but you need `ban/remove <site>` for each of its sites.
