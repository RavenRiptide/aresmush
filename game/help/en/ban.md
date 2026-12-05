---
toc: ~admin~ Managing the Game
summary: Banning trolls.
aliases:
- ban
- siteban
- sitelock
---

# Banning Trolls

See the [Dealing with Harassment and Abuse tutorial](/help/trouble_tutorial) for general information about handling troublesome players.

> **Permission Required:** These commands require the Admin role.

Banning a site doesn't target a particular character, but a particular IP or hostname.  It prevents ANY characters from logging in, being created, or accessing the web portal from that site.  Be aware that this could potentially block _other_ players logging in from the same ISP.

The `ban` command bans a player along with every character registered to their email address (for more information about registration, see `help manage_alts`). For each character, it blocks the character's last IP address, disconnects the character if they're online, and resets the character's password. It also stops anyone from registering characters with that email, and opens a trouble job that lists the characters and their IP addresses. The characters keep their approval, so the idle sweep doesn't destroy them.

`ban <name>=<reason>` - Bans the player who plays `<name>`, with all their registered characters, for `<reason>`.
`ban/list` - Shows the ban list.

You can also manually add and remove a site to the banned list without specifying a particular player. You can use this to ban people preemptively, or to manually tweak the host/IP on someone's ban (after deleting the old one).

`ban/add <site>=<note>` - Adds an entry to the banned list.
`ban/remove <site>`  - Deletes an entry from the banned list.
%t **Note:** `ban/remove` doesn't lift the player's email ban or unblock the ban's other sites. To lift a player's whole ban, use `alt/unban <name or email>`.

A few notes about `ban/add`:

- This is a ‘contains’ search, so listing verizon.net would block 123.456.pool.verizon.net and 678.901.pool.verizon.net, etc.  Wildcards (like *) are NOT supported. 
- Be wary of making the match too broad. You don’t want to block an entire region of the country.
- Using ban/add doesn't do all of the player-specific actions that the regular ban command does.

