# Learn path: Duolingo look (short design)

**Why:** The user finds the zig-zag circles with titles beside them unattractive and wants the nodes to look like
Duolingo's. This changes the UI only; the structure stays as it is (1 goal = 1 node).

**Approaches considered:**
- A: same structure, Duolingo-style UI. **Picked.**
- B: one step per node, with goals as unit banners. Rejected; the user said "I'm talking about the UI, not the
  structure".

**Design** (mockup: `.superpowers/brainstorm/6127-1795862457/content/duo-ui.html`):
- **Nodes** are 3D ovals in the level colour, with a darker bottom lip, and they sink while pressed.
  - reached: ✓
  - current: ★, a progress ring, and a bobbing **START** bubble above the node
  - started: the goal's number and a progress ring
  - not started: grey-lavender with the goal's number, still tappable (no locking)
- **The path** snakes smoothly left and right. There is no dotted line.
- **Titles** no longer sit beside the nodes. A goal's title shows in its card.
- **Level header:** a full-width banner in the level colour reading "LEVEL N5" over the title.
- **The card** is filled with the level colour and has an arrow pointing at its node. It holds:
  - a white 3D **START** button, which reads **REVIEW** on a reached goal;
  - the **See all steps** link.
- **Unchanged:**
  - tap behaviour, and what Start, Review and See all steps do;
  - the scroll to the current node;
  - the node semantics label;
  - no locking.

**Builder's calls:**
- The bubble bobs a few times, then rests. It does not bob when animations are turned off. A bubble that bobs forever
  would never let a screen (or a test) settle.
- The buttons use upper-case copy ("START", "REVIEW").
- The card-closing tap area is excluded from semantics.

**Non-goals:** no structural change, no mascot or other Duolingo art or brand colours, no XP.
