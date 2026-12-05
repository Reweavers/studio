# DateTime and Clock, not Date

**Rule.** Work with dates and times through Effect's `DateTime` module and the `Clock`, never `new Date()` or `Date.now()`.

**Why.** Current time read through the `Clock` can be moved by `TestClock` in a test, and `DateTime` parses safely and handles time zones explicitly.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Working with DateTime".
