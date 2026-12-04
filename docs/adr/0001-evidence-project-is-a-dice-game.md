# The evidence project is a dice game, not a booking app

The evidence phase, the only source of evidence for opening the throttle, now runs on Sum of a Kind, a live multiplayer dice game much like Triple Yahtzee with slightly different rules, instead of the appointment-booking app the spec was assembled around. People the human knows will play it, and a failure costs little. It needs no service beyond Cloudflare: no email, and no Google or other sign-in (a player joins through a game link and a typed name). Decided by the human on 2026-12-04.

## Considered Options

- **The booking app.** Its users would have sent more user reports, and it would have tested the outside services later projects may need (OAuth, a calendar API, email). But a failure would cost a real business its bookings, and it brought by-hand Google setup, email restrictions and two unconfirmed Google and email questions.
- **Sum of a Kind.** Low stakes, and only Cloudflare to set up. Its live play (a Durable Object per game holding the players' WebSockets, played in phone browsers while the players talk on a separate video call) is the first real use of Durable Objects, and it puts the open question of Free's 10 ms CPU cap to the test on previews. The single-player Elm app at `github.com/yarrow/qdice` is a reference for its rules and layout only: the studio builds the game from tickets.

## Consequences

- The dials, their thresholds and auto-merge stay as written. Lower stakes make the evidence phase safer to run, not its evidence stronger, because the trust it builds carries to later projects.
- Fewer user reports means explore's dial (search G) may take longer to earn. No ticket source is added to make up for it.
- OAuth and email stay untested until a later project needs them, and that project carries those checks.
- The game's own rules and terms live in its repo, not in the studio's glossary.
