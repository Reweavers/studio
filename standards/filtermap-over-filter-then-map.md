# One combinator over a filter-then-map chain

**Rule.** Use `Array.filterMap` with a `Result` callback instead of `Array.filter` then `Array.map` when the map depends on what the filter tested.

**Why.** One pass keeps the test and the value it unlocks together, so the map cannot run on an element the filter's narrowing no longer covers.

**Source.** topstone, `CODING_STANDARDS.md`, "One Effect combinator over a chain".
