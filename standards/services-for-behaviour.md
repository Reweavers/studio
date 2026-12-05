# Behaviour lives in services

**Rule.** Put behaviour that does I/O or that other code depends on in a service that extends `Context.Service`, with its implementation as a static `layer`.

**Why.** A service is the seam a test replaces with a fake Layer, and the requirement shows up in the type of every Effect that uses it, so nothing reaches a database or the network unseen.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Writing Effect services".
