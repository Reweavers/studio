import { Effect, Layer } from 'effect'
import { BrowserHost } from 'effect/ui/html'

import { Counter } from './Counter'

const Main = Layer.unwrap(
  Effect.gen(function* () {
    const root = document.getElementById('root')
    if (root === null) {
      return yield* Effect.die(new Error('index.html has no #root element'))
    }
    return BrowserHost.mount(Counter, {}, root)
  }),
)

Layer.launch(Main).pipe(Effect.runFork)
