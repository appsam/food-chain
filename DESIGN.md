# Food Chain UI System

## 0. Research log

- Authoritative inputs: Todo 5, gameplay overlay/input/display scenarios, and the Korean player/economy contract. Locked gameplay timing, slot counts, overlay authority, and disabled external purchases remain upstream concerns.
- Reference shortlist: IBM Carbon for operational token rigor; PlayStation game HUDs for edge anchoring and world exposure; Sentry for dense status hierarchy. The selected direction combines Carbon-like spacing and focus rules with a compact game HUD.
- Live-screen research: Pokemon GO supported edge controls and exposed play space; Sleeper supported strong icon hierarchy. Royal Match's nested, saturated panels and Heroic Labs' marketing composition were rejected.
- Generated previews were used only to compare geometry. Concept A's desktop edge rhythm and Concept C's restrained modal hierarchy were selected; no generated pixels ship in the product.
- `ui-ux-db` suggestions for a purple pixel-art/funnel treatment were rejected because they conflict with the quiet utilitarian, multi-semantic-hue contract.

## 1. Design intent

The interface is a quiet tactical instrument panel over a bright world. Information lives at the edges, the center stays exposed, and every colored accent communicates state. The shell must feel production-ready at first glance without competing with play.

## 2. Visual language

- Near-black neutral surfaces with cyan accent, green success, amber warning, and coral danger.
- Compact, mostly rectangular geometry with 4-8 px corners; no gradients, decorative glow fields, nested cards, or marketing sections.
- Hairline dividers, clear labels, and short status chips provide hierarchy. Color is never the only state cue.
- Original primitive line icons are built from Roblox Frames. No uploaded texture, marketplace model, SVG, or external asset ID is allowed.

## 3. Layout system

- Full-screen non-modal phase HUD, one modal host, one toast host, and one tooltip host.
- Safe-area anchored top status and bottom command rails preserve the playable center.
- Mandatory controls use fixed token sizes (48/56/64/72 px) and an 8 px rhythm. Font sizes never derive from viewport width.
- Four fixed validation profiles: 1920x1080, 1366x768, iPhone 14 Pro Max landscape (932x430), and iPad Pro 11 landscape (1194x834).
- Exactly six raw ingredient slots and exactly two Active slots remain separate in every profile.

## 4. Typography

- Roblox Gotham is the system face because it is local, readable, and supports English/Korean without an external font asset.
- Token sizes: 12 caption, 14 label, 16 body, 20 title, and 28 display.
- User text scaling is bounded to 0.90-1.15 and changes text only, preserving control geometry.
- Korean labels may wrap to two lines; long notification copy may wrap to three. Truncation is reserved for non-critical secondary labels.

## 5. Interaction and accessibility

- Minimum touch target: 48 px. Attack is 72 px, interact is 64 px, contextual/Active/dash actions are 56 px.
- Every icon command has a localized visible label, an accessibility-name attribute, keyboard/gamepad selection, and a hover/focus tooltip.
- Focus uses a 2 px high-contrast stroke. Disabled controls retain readable labels and add a non-color state marker.
- Reduced motion removes transition time. Color assist adds semantic text markers. Settings persist for the mounted client session.

## 6. Components

- `PhaseStatus`, `HealthStatus`, and `ScoreStatus`: compact top-level HUD surfaces.
- `IngredientSlot` and `ActiveSlot`: flat inventory cells, never cards inside cards.
- `IconButton`: primitive icon, label, focus treatment, and tooltip behavior.
- `ModalHost`: one active overlay selected by locked priority; recipe/inventory, replacement, settings, and generic status shells.
- `ToastHost`: deterministic, deduplicated two-second errors that do not mutate shell state.
- `SectorIdentity`: one original low-poly landmark family and a Gotham world label per collection sector; decorative parts never collide or query.
- `GameplaySilhouette`: primitive-only ingredient, recipe, and gadget markers that remain legible at the mobile-low effect tier.
- `MandatoryTelegraph`: fixed-shape trap and arena-boundary markers. Quality, motion, color assist, and paid skins may add labels or reduce decoration but never change warning footprint or timing.
- `PresentationFeedback`: non-authoritative hit, score, craft, and pickup feedback with simultaneous visual and spatial-audio hooks; gameplay outcomes never read presentation state.

## 7. Tokens and states

All color, spacing, radius, type, control, motion, safe-area, and z-order values live in `DesignTokens.luau`. Semantic colors are distinct. Modal z-order exceeds HUD; toast exceeds modal. Overlay priorities live in `OverlayConfig.luau`, separate from gameplay state authority.

World-presentation color, geometry, lighting, audio attenuation, telegraph footprint, effect-quality, and launch-capture tokens live in `PresentationConfig.luau`. `DesktopHigh` and `MobileLow` may vary decorative density only. `ColorAssist` adds short semantic labels, and `ReducedMotion` removes transitions without removing mandatory warnings. Phase lighting stays bright enough to preserve collision edges and uses no blur, gradients, or decorative glow.

## 8. Quality dials

- `DESIGN_VARIANCE: 4` - recognizable game controls with restrained original composition.
- `MOTION_INTENSITY: 3` - fast feedback, no ornamental motion, fully removable.
- `VISUAL_DENSITY: 8` - compact status and command surfaces with deliberate breathing room.

Before product-screen composition, the primitive showcase is exercised through the preview state and the Studio UI suite. Each UI-changing pass is followed by screenshot-based visual QA.
