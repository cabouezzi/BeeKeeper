# UI rules

Read the root `AGENTS.md` before you change this layer.

```text
UI/<Feature>/
  <Feature>View.swift
  <Feature>ViewModel.swift
  Components/
  Scene/                  Use this folder when the feature has a game scene.
UI/Shared/                Put shared visual parts here.
```

- Name each folder for a player feature, such as `Apiary`, `Bees`, or `Shop`.
- Put feature views, view models, and local components in the feature folder.
- Move a component to `UI/Shared/` only after a second feature uses it.
- Let views show state and send player actions to a view model.
- Let view models call Core rules and injected service or provider protocols.
- Use `@Observable` for UI state when the app target supports iOS 17 or later.
- Use `async` and `await` for actions that call a service.
- Do not put game rules, saved data code, or SDK clients in views or view models.
- Put SceneKit nodes, cameras, animation, and input handling in `Scene/`.
- Show Core models with scene nodes. Do not use scene nodes as saved models.
- Keep frame updates in the scene renderer. Send only needed state changes to SwiftUI.
- Keep mutable UI state on the main actor.

Move current `*UI/` folders one feature at a time.

## Visual style

- Match the honey icon. Use rounded shapes, bold dark outlines, and warm colors.
- Use small glossy highlights and raised buttons for a cartoon style.
- Keep text clear. Apply shadows to shapes, not to text.
- Use the structure info card as the first example of this style.

## Colors

- Use the semantic colors in `UI/Shared/GameColors.swift`.
- Use separate names for resources, primary actions, surfaces, text, focus, and disabled controls.
- Do not add inline RGB values or use system orange for themed UI.
- Change a shared color at its source. Do not copy its RGB values into a view.
- Apply button shadows to one background shape. Do not draw a second button as a shadow.

## Costs and timed actions

- Show all resource costs and the duration before a timed action.
- Use the same Core rules for displayed terms and game jobs.
- Keep full cost precision. Let long costs wrap or scroll.
- Check small screens, large text, and disabled states.

## Shared panels

- Reuse shared panel styles. Choose a modal, bounded panel, or bottom drawer for the feature.
- Keep bee actions visible outside the list and stats scroll areas.
- Give the shop its own full-width bottom shelf. Do not use the information panel shell.
- Put category tabs above the shelf and product cards in one horizontal row.
- Use category icons with accessible names. Join the selected tab to the shelf without a bottom border.
- Use shared surface colors for cards and tabs. Use primary button colors for actions.
- Use each card's price strip as its purchase button. Keep all costs visible.
- Animate the keeper above the shop. Use a fade when Reduce Motion is on.
- Reuse the shared wood, inset, close, and button views for information panels.
- Use `GameResourceCost` for cost values and icons.
- Keep long lists separate from the selected item's details.
- Refresh shop availability while the panel is open. Check resources again before selection.
