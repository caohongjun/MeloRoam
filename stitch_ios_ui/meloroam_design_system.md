---
name: "MeloRoam — Carbon & Ember Audio"
description: "High-craft dark charcoal and warm ember-orange design system for an offline iOS audiophile music player."
---

## Overview

MeloRoam is an offline-first iOS music player built for personal music collections in Japan and English-speaking regions. The aesthetic pairs a deep, non-reflective carbon-black canvas with warm ember-orange accents and crisp white interactive highlights, evoking high-end Japanese hi-fi audio hardware. Every surface is calm, tactile, and distraction-free so album artwork, lossless metadata, and synced lyrics take center stage.

## Colors

The palette is anchored in neutral carbon blacks (`#121212` to `#282828`) rather than pure `#000000` or warm browns, preventing light text halation while letting album artwork glow. **Ember Orange** (`#F96D2B`) is reserved strictly for active playback state, progress waveforms, active lyrics, and primary toggles. High-emphasis pill CTAs use crisp **Inverse Surface** (`#F5F5F5` with `#121212` label) for unmistakable hierarchy. For the **Light / System** theme option in Settings, keep the same tonal hierarchy by mapping surfaces to soft off-whites (`#F7F7F8` canvas, `#FFFFFF` cards) and darkening Ember Orange (`#C84B0E`) for ≥4.5:1 text contrast.

```yaml
colors:
  accent: "#F96D2B"
  accent-soft: "#3A2014"
  success: "#34C759"
  warning: "#FF9F0A"
  error: "#FF453A"
  dark:
    primary: "#F96D2B"
    on-primary: "#121212"
    primary-container: "#3A2014"
    surface: "#121212"
    surface-dim: "#0D0D0D"
    surface-container-low: "#181818"
    surface-container: "#1E1E1E"
    surface-container-high: "#282828"
    surface-container-highest: "#333333"
    on-surface: "#F5F5F5"
    on-surface-variant: "#9A9A9A"
    outline: "#6E6E73"
    outline-variant: "#2C2C2E"
    inverse-surface: "#F5F5F5"
    inverse-on-surface: "#121212"
```

## Typography

**Red Hat Text** provides geometric clarity for screen titles, artist names, and track headers. **Instrument Sans** handles body copy, metadata rows, and settings labels with clean legibility at small mobile sizes. **Spline Sans Mono** renders timestamps (`0:58 / 2:46`), audio specs (`FLAC · 96kHz/24-bit`), and track indices with `tabular-nums`.

```yaml
typography:
  display-lg:
    fontFamily: "Red Hat Text"
    fontSize: 40px
    fontWeight: 600
    lineHeight: 44px
    letterSpacing: -0.75px
  display-lg-mobile:
    fontFamily: "Red Hat Text"
    fontSize: 32px
    fontWeight: 600
    lineHeight: 36px
    letterSpacing: -0.5px
  headline-lg:
    fontFamily: "Red Hat Text"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 34px
    letterSpacing: -0.4px
  headline-md:
    fontFamily: "Red Hat Text"
    fontSize: 22px
    fontWeight: 600
    lineHeight: 28px
    letterSpacing: -0.25px
  title-lg:
    fontFamily: "Red Hat Text"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.15px
  title-md:
    fontFamily: "Red Hat Text"
    fontSize: 16px
    fontWeight: 500
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Instrument Sans"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: 0px
  body-md:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Instrument Sans"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0.2px
  label-sm:
    fontFamily: "Instrument Sans"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0.25px
  mono-md:
    fontFamily: "Spline Sans Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0px
```

## Layout & Spacing

Mobile-first iOS layout (`390px` viewport) using a fluid single-column grid with `20px` horizontal page margins and `12px`–`16px` vertical gaps between cards. Bottom-anchored navigation reserves `84px` for the tab bar plus `68px` when the persistent mini-player is active.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 20px
  section: 28px
  page-margin: 20px
```

## Elevation & Depth

Depth is achieved through **tonal layering** and **hairline ghost borders** (`1px solid outline-variant`) rather than heavy drop shadows. The canvas sits at `surface` (`#121212`), grouped cards and list containers (`rounded-xl divide-y divide-dark-outline-variant`) sit at `surface-container` (`#1E1E1E`), and active or selected rows sit at `surface-container-high` (`#282828`). The **MeloRoam Pro** conversion card uses a subtle warm ember gradient (`from-dark-primary-container/60` into `surface-container`) with an `accent/50` hairline border. Avoid neon glows or backdrop-heavy glassmorphism except for subtle frosted floating bars (`backdrop-blur-md` on the bottom tab bar and mini-player).

## Shapes

Generous, tactile corner radii inspired by physical audio gear and modern iOS cards: `24px` (`xl`) on primary cards and album artwork frames, `16px` (`lg`) on nested list containers and mini-player bars, `12px` (`md`) on medium thumbnails, and `9999px` (`full`) on primary action pills, toggles, circular transport buttons, and the borderless circular vinyl brand emblem (black vinyl with orange `MELOROAM` center label).

```yaml
rounded:
  sm: 6px
  DEFAULT: 12px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Interactions feel immediate and mechanical like a precision volume dial. State changes (play/pause, favorite heart, toggle switch) snap in `120ms`, while sheet/player expansions decelerate smoothly over `240ms`.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

Concise, calm, and technical without jargon. Use sentence case for labels and status messages, title case for navigation tabs and screen headers, and verb-led labels for actions (`Import Music`, `Scan Folders`, `Unlock Pro`). Timestamps and audio specs always use tabular monospace figures (`03:42`, `FLAC · 96kHz/24-bit`).

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **List** → `@components/list.html` — `list-single`, `list-two-line`, `list-leading-icon`, `list-trailing-action`, `list-interactive`, `list-interactive-2`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
- **Toggle** → `@components/toggle.html` — `toggle-standard`, `toggle-label`, `toggle-description`
