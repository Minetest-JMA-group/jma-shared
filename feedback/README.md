# Feedback

Adds the `/feedback [text]` command and a formspec for players to send feedback
to the server admins. Feedback is relayed through the `relays` mod to the
XMPP and Discord feedback destinations. It is also appended to
`<feedback_path>/<player>.txt` when `feedback_path` is set and the mod has an
insecure environment, i.e. it is listed in `secure.trusted_mods`.

Each player may send two feedbacks (one initial message and one optional
follow-up) within a one-hour window. The limit is kept in memory and resets on
server restart.

Settings:

- `feedback_path`: directory for the per-player feedback files. If unset,
  feedback is only relayed.
- `feedback_min_playtime`: total playtime in seconds required to send feedback.
  Defaults to 0.

License: AGPL-3.0-or-later
