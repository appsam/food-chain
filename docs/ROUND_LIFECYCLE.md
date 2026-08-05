# Authoritative round lifecycle

`RoundService` is the only writer of round phase, roster, seed, and deadline state. Its normal
server-owned path is:

```text
WAITING_FOR_6 -> Intermission -> Phase1Opening -> Phase1Main -> Phase1Frenzy
              -> Transition -> Phase2 -> Results -> WAITING_FOR_6
```

`WAITING_FOR_6` is untimed. The seven timed segments are respectively 20, 30, 150, 30, 10, 180,
and 20 seconds, for exactly 440 seconds from Intermission start to recovery. Production always
requires 6 players and caps a locked roster at 12. A one-player runtime minimum is available only
through the Todo 7 Studio test entry point, which rejects calls outside Studio and outside a
`todo7:` test.

Intermission starts when the connected candidate count reaches the configured minimum, but the
roster remains open for its full 20 seconds. Eligible joins and reconnects remain candidates until
the server processes the Intermission deadline. That deadline is processed before a join carrying
the same server timestamp; the server then atomically selects at most 12 candidates in lobby order,
publishes the locked roster, and enters `Phase1Opening` with its coherent 30-second deadline. If
fewer than the minimum remain, the server recovers to `WAITING_FOR_6` instead of starting an
undersized round.

A connected locked identity is `ActiveRoster`; a locked disconnect is `DisconnectedRoster`.
Reconnecting the same identity does not re-enter the match and becomes `Waiting` until recovery.
Players joining after lock remain `Lobby`, including overflow beyond 12. Before lock,
disconnect/reconnect returns one identity to the candidate queue. On normal recovery, connected
identities become eligible candidates for the next round.

If Intermission reaches its deadline below minimum, it takes
`INTERMISSION_ROSTER_BELOW_MINIMUM` to `WAITING_FOR_6`. If every connected member of the locked
roster is gone in any later timed phase, the server takes the explicit abort edge with
`ABORT_NO_CONNECTED_ROSTER`; it never waits forever for a missing roster. Remaining connected
roster members continue when the roster is nonempty.

The server publishes typed snapshots and transition events. The only accepted client round intent
is a sequence-checked, rate-limited `RequestSnapshot`. Phase-advance and rematch payloads are
classified as forged and cannot mutate phase, deadline, roster, transition history, seed, or tie
ordering. Tie ordering is derived reproducibly from the published round seed and locked roster.
