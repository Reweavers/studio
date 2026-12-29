# A Worker test checks each response's status and body

**Rule.** Every response a Worker route gives, error responses and other methods' answers included, has a Worker test that checks its status and its body, a JSON body decoded with a Schema naming every field the route sends; a field or body no test checks is dropped or gets a test.

**Why.** A test that checks only the status passes on a 400 or 404 from somewhere else, and one that decodes only some fields lets the rest change unseen, so a response's shape can break, or a new answer like a 405 appear, without the Worker test failing.

**Source.** Automated review's "no standard yet" findings on Reweavers/scratch PRs #35, #64, #66, #68 and #70 (sharpen inputs I1, I14, I16, I18 and I20).
